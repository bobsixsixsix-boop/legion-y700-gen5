/*
    KWin - the KDE window manager
    This file is part of the KDE project.

    SPDX-FileCopyrightText: 2021 Aleix Pol Gonzalez <aleixpol@kde.org>

    SPDX-License-Identifier: GPL-2.0-or-later
*/
// own
#include "screentransform.h"
#include "core/outputconfiguration.h"
#include "core/outputlayer.h"
#include "core/rendertarget.h"
#include "core/renderviewport.h"
#include "effect/effecthandler.h"
#include "opengl/glutils.h"
#include "scene/workspacescene.h"

#include <QDebug>
#include <QtMath>
#include <cmath>

// y700 changes against KWin 6.6 (wuji, 11-13: the original showed a black screen for the whole rotation):
//   the snapshot is painted over its whole device size (the cause of the black, see addScreen);
//   the snapshot is GL_RGBA8, not GL_RGBA16F (half-float render targets are optional on GLES / Adreno);
//   a framebuffer that is not complete drops the animation (plain rotation) instead of drawing from it;
//   the corners the turning picture leaves are filled with the same picture, scaled up, blurred and dimmed (no black edges);
//   400 ms instead of 250 (owner: 「转太快了」);
//   a "y700st: captured" line in the journal per rotation, with two pixels of the snapshot (0,0,0,0 = empty again);
//   (gen5, 11-13) sizes unrounded: the live texture is the viewport's device size and the quads its renderRect. At a
//   scale like 1.9 screen->geometry() is rounded (1600x1003 for 1600x1002.1), and times the scale that is 3040x1906
//   for a 3040x1904 scene: the picture was stretched by two rows and jumped by them when the animation ended.
static QString probe(KWin::GLFramebuffer *fb, int x, int y)
{
    if (fb) {
        KWin::GLFramebuffer::pushFramebuffer(fb);
    }
    while (glGetError() != GL_NO_ERROR) { }
    unsigned char px[4] = {0, 0, 0, 0};
    glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, px);
    const GLenum err = glGetError();
    if (fb) {
        KWin::GLFramebuffer::popFramebuffer();
    }
    return err ? QStringLiteral("glerr 0x%1").arg(err, 0, 16) : QStringLiteral("%1,%2,%3,%4").arg(px[0]).arg(px[1]).arg(px[2]).arg(px[3]);
}

using namespace std::chrono_literals;

namespace KWin
{

Y700ScreenTransformEffect::Y700ScreenTransformEffect()
    : Effect()
{
    m_shader = ShaderManager::instance()->generateShaderFromFile(
        ShaderTrait::MapTexture,
        QStringLiteral(":/effects/y700-screentransform/shaders/crossfade.vert"),
        QStringLiteral(":/effects/y700-screentransform/shaders/crossfade.frag"));

    if (m_shader) {
        m_modelViewProjectioMatrixLocation = m_shader->uniformLocation("modelViewProjectionMatrix");
        m_blendFactorLocation = m_shader->uniformLocation("blendFactor");
        m_brightnessLocation = m_shader->uniformLocation("brightness");
        m_coverLocation = m_shader->uniformLocation("cover");
        m_previousTextureLocation = m_shader->uniformLocation("previousTexture");
        m_currentTextureLocation = m_shader->uniformLocation("currentTexture");
    } else {
        qWarning() << "y700st: shader failed to compile/load; screen transform effect disabled";
    }

    const QList<LogicalOutput *> screens = effects->screens();
    for (auto screen : screens) {
        addScreen(screen);
    }
    connect(effects, &EffectsHandler::screenAdded, this, &Y700ScreenTransformEffect::addScreen);
    connect(effects, &EffectsHandler::screenRemoved, this, &Y700ScreenTransformEffect::removeScreen);
}

Y700ScreenTransformEffect::~Y700ScreenTransformEffect() = default;

bool Y700ScreenTransformEffect::supported()
{
    return effects->compositingType() == OpenGLCompositing && effects->animationsSupported();
}

// y700: the cover layer is blurred by sampling small mip levels (cheap: no extra pass); trilinear, clamped at the edges
static constexpr int MipLevels = 6;
static void prepareMipmaps(GLTexture *texture)
{
    texture->setFilter(GL_LINEAR_MIPMAP_LINEAR);
    texture->setWrapMode(GL_CLAMP_TO_EDGE);
    texture->bind();
    texture->generateMipmaps();
    texture->unbind();
}

qreal transformAngle(OutputTransform current, OutputTransform old)
{
    auto ensureShort = [](int angle) {
        return angle > 180 ? angle - 360 : angle < -180 ? angle + 360
                                                        : angle;
    };
    // % 4 to ignore flipped cases (for now)
    return ensureShort((int(current.kind()) % 4 - int(old.kind()) % 4) * 90);
}

void Y700ScreenTransformEffect::addScreen(LogicalOutput *screen)
{
    connect(screen, &LogicalOutput::aboutToChange, this, [this, screen](OutputChangeSet *changeSet) {
        const OutputTransform transform = changeSet->transform.value_or(screen->transform());
        if (screen->transform() == transform) {
            return;
        }

        // Avoid including this effect while capturing previous screen state.
        m_capturing = true;
        auto resetCapturing = qScopeGuard([this]() {
            m_capturing = false;
        });

        effects->makeOpenGLContextCurrent();
        auto texture = GLTexture::allocate(GL_RGBA8, screen->pixelSize(), MipLevels);
        if (!texture) {
            qWarning() << "y700st: snapshot texture allocation failed" << screen->pixelSize();
            m_states.remove(screen);
            return;
        }
        if (!m_shader) {
            return;
        }
        auto &state = m_states[screen];
        state.m_oldTransform = screen->transform();
        state.m_oldGeometry = screen->geometryF();
        state.m_timeLine.reset();
        state.m_timeLine.setDuration(std::chrono::milliseconds(long(animationTime(400ms))));
        state.m_timeLine.setEasingCurve(QEasingCurve::InOutCubic);
        state.m_angle = transformAngle(changeSet->transform.value(), state.m_oldTransform);
        state.m_prev.texture = std::move(texture);
        state.m_prev.framebuffer = std::make_unique<GLFramebuffer>(state.m_prev.texture.get());
        RenderTarget renderTarget(state.m_prev.framebuffer.get(), screen->blendingColor());

        Scene *scene = effects->scene();
        SceneView delegate(scene, screen, nullptr, nullptr);
        delegate.setViewport(screen->geometryF());
        delegate.setScale(screen->scale());
        scene->prePaint(&delegate);
        // y700: paint() takes a device region; KWin passes screen->geometry() (logical), so at scale 2 only the
        // top-left quarter was drawn and three quarters of the snapshot stayed black (wuji: 「黑四分之三」)
        scene->paint(renderTarget, QPoint(), Region(0, 0, screen->pixelSize().width(), screen->pixelSize().height()));
        scene->postPaint();

        const QSize ps = screen->pixelSize();
        qWarning() << "y700st: captured" << ps << "fbo valid" << state.m_prev.framebuffer->valid()
                   << "centre" << probe(state.m_prev.framebuffer.get(), ps.width() / 2, ps.height() / 2)
                   << "corner" << probe(state.m_prev.framebuffer.get(), ps.width() / 4, ps.height() / 4)
                   << "angle" << state.m_angle;
        if (!state.m_prev.framebuffer->valid()) {
            m_states.remove(screen);
            return;
        }
        prepareMipmaps(state.m_prev.texture.get());
    });
}

void Y700ScreenTransformEffect::removeScreen(LogicalOutput *screen)
{
    screen->disconnect(this);
    if (auto it = m_states.find(screen); it != m_states.end()) {
        effects->makeOpenGLContextCurrent();
        m_states.erase(it);
    }
}

void Y700ScreenTransformEffect::prePaintScreen(ScreenPrePaintData &data, std::chrono::milliseconds presentTime)
{
    m_currentView = data.view;
    auto it = m_states.find(data.screen);
    if (it != m_states.end()) {
        it->m_timeLine.advance(presentTime);
        if (it->m_timeLine.done()) {
            m_states.remove(data.screen);
        }
    }

    effects->prePaintScreen(data, presentTime);
}

static GLVertexBuffer *texturedRectVbo(const QRectF &geometry, qreal scale)
{
    GLVertexBuffer *vbo = GLVertexBuffer::streamingBuffer();
    vbo->reset();
    vbo->setAttribLayout(std::span(GLVertexBuffer::GLVertex2DLayout), sizeof(GLVertex2D));

    const auto opt = vbo->map<GLVertex2D>(6);
    if (!opt) {
        return nullptr;
    }
    const auto map = *opt;

    auto deviceGeometry = scaledRect(geometry, scale);

    // first triangle
    map[0] = GLVertex2D{
        .position = QVector2D(deviceGeometry.left(), deviceGeometry.top()),
        .texcoord = QVector2D(0.0, 1.0),
    };
    map[1] = GLVertex2D{
        .position = QVector2D(deviceGeometry.right(), deviceGeometry.bottom()),
        .texcoord = QVector2D(1.0, 0.0),
    };
    map[2] = GLVertex2D{
        .position = QVector2D(deviceGeometry.left(), deviceGeometry.bottom()),
        .texcoord = QVector2D(0.0, 0.0),
    };

    // second triangle
    map[3] = GLVertex2D{
        .position = QVector2D(deviceGeometry.left(), deviceGeometry.top()),
        .texcoord = QVector2D(0.0, 1.0),
    };
    map[4] = GLVertex2D{
        .position = QVector2D(deviceGeometry.right(), deviceGeometry.top()),
        .texcoord = QVector2D(1.0, 1.0),
    };
    map[5] = GLVertex2D{
        .position = QVector2D(deviceGeometry.right(), deviceGeometry.bottom()),
        .texcoord = QVector2D(1.0, 0.0),
    };

    vbo->unmap();
    return vbo;
}

static qreal lerp(qreal a, qreal b, qreal t)
{
    return (1 - t) * a + t * b;
}

static QRectF lerp(const QRectF &a, const QRectF &b, qreal t)
{
    QRectF ret;
    ret.setWidth(lerp(a.width(), b.width(), t));
    ret.setHeight(lerp(a.height(), b.height(), t));
    ret.moveCenter(b.center());
    return ret;
}

void Y700ScreenTransformEffect::paintScreen(const RenderTarget &renderTarget, const RenderViewport &viewport, int mask, const Region &deviceRegion, LogicalOutput *screen)
{
    auto it = m_states.find(screen);
    if (!m_shader || it == m_states.end() || !m_currentView || m_currentView->backendOutput() != screen->backendOutput()) {
        effects->paintScreen(renderTarget, viewport, mask, deviceRegion, screen);
        return;
    }

    // Render the screen in an offscreen texture.
    const QSize nativeSize = viewport.deviceSize();
    const GLenum liveFmt = renderTarget.texture() ? renderTarget.texture()->internalFormat() : GL_RGBA8;
    if (!it->m_current.texture || it->m_current.texture->size() != nativeSize
        || it->m_current.texture->internalFormat() != liveFmt) {
        it->m_current.texture = GLTexture::allocate(liveFmt, nativeSize, MipLevels);
        if (!it->m_current.texture) {
            m_states.remove(screen);
            effects->paintScreen(renderTarget, viewport, mask, deviceRegion, screen);
            return;
        }
        it->m_current.framebuffer = std::make_unique<GLFramebuffer>(it->m_current.texture.get());
        if (!it->m_current.framebuffer->valid()) {
            qWarning() << "y700st: live framebuffer not complete, format" << Qt::hex << liveFmt;
            m_states.remove(screen);
            effects->paintScreen(renderTarget, viewport, mask, deviceRegion, screen);
            return;
        }
    }

    RenderTarget fboRenderTarget(it->m_current.framebuffer.get(), renderTarget.colorDescription());
    RenderViewport fboViewport(viewport.renderRect(), viewport.scale(), fboRenderTarget, QPoint());

    GLFramebuffer::pushFramebuffer(it->m_current.framebuffer.get());
    effects->paintScreen(fboRenderTarget, fboViewport, mask, deviceRegion, screen);
    GLFramebuffer::popFramebuffer();
    prepareMipmaps(it->m_current.texture.get());

    const qreal blendFactor = it->m_timeLine.value();
    const QRectF screenRect = viewport.renderRect();
    const qreal angle = it->m_angle * (1 - blendFactor);

    const auto scale = viewport.scale();

    // Projection matrix + rotate transform.
    const QVector3D transformOrigin(screenRect.center());
    QMatrix4x4 modelViewProjectionMatrix(viewport.projectionMatrix());
    modelViewProjectionMatrix.translate(transformOrigin * scale);
    modelViewProjectionMatrix.rotate(angle, 0, 0, 1);
    modelViewProjectionMatrix.translate(-transformOrigin * scale);

    glActiveTexture(GL_TEXTURE1);
    it->m_prev.texture->bind();
    glActiveTexture(GL_TEXTURE0);
    it->m_current.texture->bind();

    // Clear the background.
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);

    const QRectF quad = lerp(it->m_oldGeometry, screenRect, blendFactor);
    GLVertexBuffer *vbo = texturedRectVbo(quad, scale);
    if (!vbo) {
        qWarning() << "y700st: vbo map failed";
        return;
    }

    ShaderManager *sm = ShaderManager::instance();
    sm->pushShader(m_shader.get());
    m_shader->setUniform(m_modelViewProjectioMatrixLocation, modelViewProjectionMatrix);
    m_shader->setUniform(m_blendFactorLocation, float(blendFactor));
    m_shader->setUniform(m_currentTextureLocation, 0);
    m_shader->setUniform(m_previousTextureLocation, 1);

    vbo->bindArrays();
    // y700: no black corners while the picture turns (as iOS): the same picture underneath, scaled up just enough
    // that the turned quad covers the whole screen, and dimmed. k: the smallest scale whose rotated quad contains
    // every screen corner.
    const qreal rad = qDegreesToRadians(angle), c = std::abs(std::cos(rad)), si = std::abs(std::sin(rad));
    const qreal W = screenRect.width(), H = screenRect.height();
    const qreal k = std::max((W * c + H * si) / quad.width(), (W * si + H * c) / quad.height());
    if (k > 1.001) {
        QMatrix4x4 cover(viewport.projectionMatrix());
        cover.translate(transformOrigin * scale);
        cover.rotate(angle, 0, 0, 1);
        cover.scale(k, k);
        cover.translate(-transformOrigin * scale);
        m_shader->setUniform(m_modelViewProjectioMatrixLocation, cover);
        m_shader->setUniform(m_brightnessLocation, 0.55f);
        m_shader->setUniform(m_coverLocation, 1.0f);
        vbo->draw(GL_TRIANGLES, 0, 6);
        m_shader->setUniform(m_coverLocation, 0.0f);
        m_shader->setUniform(m_modelViewProjectioMatrixLocation, modelViewProjectionMatrix);
    }
    m_shader->setUniform(m_brightnessLocation, 1.0f);
    m_shader->setUniform(m_coverLocation, 0.0f);
    vbo->draw(GL_TRIANGLES, 0, 6);
    vbo->unbindArrays();
    sm->popShader();

    glActiveTexture(GL_TEXTURE1);
    it->m_prev.texture->unbind();
    glActiveTexture(GL_TEXTURE0);
    it->m_current.texture->unbind();

#ifdef Y700ST_PROBE   // test builds only: one corner pixel of the output, once per rotation, mid-way
    static bool probed = false;
    if (blendFactor < 0.1) {
        probed = false;
    } else if (!probed && blendFactor > 0.3) {
        probed = true;
        qWarning() << "y700st: t" << blendFactor << "angle" << angle << "k" << k << "corner out" << probe(nullptr, 4, 4);
    }
#endif
    effects->addRepaintFull();
}

bool Y700ScreenTransformEffect::isActive() const
{
    return !m_states.isEmpty() && !m_capturing;
}

} // namespace KWin

#include "moc_screentransform.cpp"
