import Foundation
import AppKit
import MetalKit
import simd

private struct Uniforms {
    var viewport: SIMD2<Float>
}

private let kMaxInstances = 8192
private let kInFlight = 3

final class SnowView: MTKView, MTKViewDelegate {

    /// экран в CG координатах (сверху-слева)
    let screenRect: CGRect
    let engine = SnowEngine()

    private let cmdQueue: MTLCommandQueue
    private var pipeline: MTLRenderPipelineState!
    private var instanceBuffers: [MTLBuffer] = []
    private var uniformBuffers: [MTLBuffer] = []
    private let semaphore = DispatchSemaphore(value: kInFlight)
    private var slot = 0

    private var lastTime = CACurrentMediaTime()
    private var prevMouse: SIMD2<Float>?
    private var mouseVel = SIMD2<Float>(0, 0)
    private var surfaceTTL: Float = 0

    // MARK: инициализация

    init(frame: CGRect, screenRect: CGRect) {
        self.screenRect = screenRect
        guard let dev = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal недоступен на этой машине")
        }
        self.cmdQueue = dev.makeCommandQueue()!
        super.init(frame: frame, device: dev)

        wantsLayer = true
        delegate = self
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        framebufferOnly = true
        autoResizeDrawable = false
        drawableSize = frame.size            // рендерим 1x, если не ретина то попроще
        layerContentsPlacement = .scaleAxesIndependently
        enableSetNeedsDisplay = false
        preferredFramesPerSecond = 60
        isPaused = false
        (layer as? CAMetalLayer)?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor

        // Пайплайн
        let lib = dev.makeDefaultLibrary()!
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = lib.makeFunction(name: "snowVertex")
        desc.fragmentFunction = lib.makeFunction(name: "snowFragment")
        let att = desc.colorAttachments[0]!
        att.pixelFormat = colorPixelFormat
        att.isBlendingEnabled = true
        att.rgbBlendOperation = .add
        att.alphaBlendOperation = .add
        att.sourceRGBBlendFactor = .one
        att.sourceAlphaBlendFactor = .one
        att.destinationRGBBlendFactor = .oneMinusSourceAlpha
        att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try! dev.makeRenderPipelineState(descriptor: desc)

        for _ in 0..<kInFlight {
            instanceBuffers.append(dev.makeBuffer(
                length: MemoryLayout<Instance>.stride * kMaxInstances,
                options: .storageModeShared)!)
            uniformBuffers.append(dev.makeBuffer(
                length: MemoryLayout<Uniforms>.stride,
                options: .storageModeShared)!)
        }

        engine.resize(width: Float(frame.width), height: Float(frame.height))
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) не используется")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        (layer as? CAMetalLayer)?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        engine.resize(width: Float(size.width), height: Float(size.height))
    }

    // MARK: кадр экрана

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = Float(min(0.05, max(0.0005, now - lastTime)))
        lastTime = now

        // мышь просто опрашивается и поэтому не стучимся в спец возможности макоси
        let g = NSEvent.mouseLocation
        let primaryH = NSScreen.screens.first?.frame.height ?? screenRect.height
        let cur = SIMD2<Float>(Float(g.x), Float(primaryH - g.y))

        if let p = prevMouse {
            var v = (cur - p) / dt
            let len = simd_length(v)
            if len > 4000 { v *= 4000 / len }
            mouseVel = mouseVel * 0.6 + v * 0.4
        } else {
            mouseVel = SIMD2<Float>(0, 0)
        }
        prevMouse = cur

        let local = cur - SIMD2<Float>(Float(screenRect.minX), Float(screenRect.minY))

        // окна опрашиваем 3 раза в сек
        surfaceTTL -= dt
        if surfaceTTL <= 0 {
            surfaceTTL = 0.3
            engine.updateSurfaces(screenRect: screenRect)
        }

        engine.step(dt: dt, mouse: local, mouseVel: mouseVel)
        render()
    }

    private func render() {
        _ = semaphore.wait(timeout: .distantFuture)

        guard let rpd = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let cmd = cmdQueue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else {
            semaphore.signal()
            return
        }

        let ptr = instanceBuffers[slot].contents().bindMemory(to: Instance.self, capacity: kMaxInstances)
        let count = engine.buildInstances(ptr, capacity: kMaxInstances)

        var u = Uniforms(viewport: SIMD2<Float>(Float(drawableSize.width), Float(drawableSize.height)))
        memcpy(uniformBuffers[slot].contents(), &u, MemoryLayout<Uniforms>.stride)

        enc.setRenderPipelineState(pipeline)
        enc.setVertexBuffer(instanceBuffers[slot], offset: 0, index: 0)
        enc.setVertexBuffer(uniformBuffers[slot], offset: 0, index: 1)
        if count > 0 {
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        enc.endEncoding()

        let sem = semaphore
        cmd.addCompletedHandler { _ in sem.signal() }
        cmd.present(drawable)
        cmd.commit()

        slot = (slot + 1) % kInFlight
    }
}
