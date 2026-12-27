// Feeds Scene.m's triangles to Metal's ray tracing, one frame at a time.

import AppKit
import Metal
import QuartzCore

final class Renderer {
    /// One pixel of the picture is this many of the screen's.
    static func pixelSize(_ scale: CGFloat) -> Int { max(1, Int((1.5 * scale).rounded())) }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let trace: MTLComputePipelineState
    private let enlarge: MTLRenderPipelineState
    private let texels, stencils: MTLBuffer
    private var frames: [Frame] = []
    private var next = 0
    private let ready = DispatchSemaphore(value: 3)
    private static let setUp: Void = ss_init()

    private final class Frame {
        let pos, tris, mats, caps, lights, face, view: MTLBuffer
        var structure: MTLAccelerationStructure?
        var scratch: MTLBuffer?
        var picture: MTLTexture?
        init?(_ d: MTLDevice) {
            func make(_ n: Int) -> MTLBuffer? { d.makeBuffer(length: n, options: .storageModeShared) }
            guard let a = make(Int(SS_MAX_TRIS) * 36), let b = make(Int(SS_MAX_TRIS) * MemoryLayout<SSTri>.stride), let c = make(Int(SS_MAX_MATS) * MemoryLayout<SSMat>.stride),
                  let e = make(Int(SS_MAX_CAPS) * MemoryLayout<SSCap>.stride), let f = make(Int(SS_MAX_LIGHTS) * MemoryLayout<SSLight>.stride),
                  let g = make(Int(SS_FACE_W * SS_FACE_H) * 4), let h = make(MemoryLayout<SSView>.stride) else { return nil }
            pos = a; tris = b; mats = c; caps = e; lights = f; face = g; view = h
        }
    }

    init?(shaders: URL) {
        _ = Self.setUp
        guard let d = MTLCreateSystemDefaultDevice(), d.supportsRaytracing, let q = d.makeCommandQueue(),
              let source = try? String(contentsOf: shaders, encoding: .utf8) else { return nil }
        device = d; queue = q
        do {
            let lib = try d.makeLibrary(source: source, options: nil)
            guard let k = lib.makeFunction(name: "trace") else { return nil }
            trace = try d.makeComputePipelineState(function: k)
            let r = MTLRenderPipelineDescriptor()
            r.vertexFunction = lib.makeFunction(name: "corner"); r.fragmentFunction = lib.makeFunction(name: "enlarge")
            r.colorAttachments[0].pixelFormat = .bgra8Unorm
            enlarge = try d.makeRenderPipelineState(descriptor: r)
        } catch { NSLog("Silicon Squad: no live picture (%@)", "\(error)"); return nil }
        var n: Int32 = 0, m: Int32 = 0
        let t = ss_texels(&n), s = ss_stencils(&m)
        guard let a = d.makeBuffer(bytes: t!, length: Int(n) * 4, options: .storageModeShared), let b = d.makeBuffer(bytes: s!, length: Int(m) * 4, options: .storageModeShared) else { return nil }
        texels = a; stencils = b
        for _ in 0..<3 { guard let f = Frame(d) else { return nil }; frames.append(f) }
    }

    private func encode(_ input: SSInput, _ f: Frame, _ cb: MTLCommandBuffer) -> MTLTexture? {
        var input = input
        func p<T>(_ b: MTLBuffer, _: T.Type) -> UnsafeMutablePointer<T> { b.contents().assumingMemoryBound(to: T.self) }
        var out = SSOut(pos: p(f.pos, Float.self), tris: p(f.tris, SSTri.self), mats: p(f.mats, SSMat.self), caps: p(f.caps, SSCap.self), lights: p(f.lights, SSLight.self),
                        face: p(f.face, UInt32.self), view: p(f.view, SSView.self), count: 0)
        ss_frame(&input, &out)
        let solid = Int(p(f.view, SSView.self).pointee.opaque), all = Int(out.count)

        let desc = MTLPrimitiveAccelerationStructureDescriptor()
        func geometry(_ from: Int, _ n: Int, _ opaque: Bool) -> MTLAccelerationStructureTriangleGeometryDescriptor {
            let g = MTLAccelerationStructureTriangleGeometryDescriptor()
            g.vertexBuffer = f.pos; g.vertexBufferOffset = from * 36; g.vertexStride = 12; g.triangleCount = n; g.opaque = opaque
            return g
        }
        desc.geometryDescriptors = [geometry(0, solid, true), geometry(solid, max(1, all - solid), false)]
        desc.usage = .preferFastBuild
        let size = device.accelerationStructureSizes(descriptor: desc)
        if f.structure == nil || f.structure!.size < size.accelerationStructureSize { f.structure = device.makeAccelerationStructure(size: size.accelerationStructureSize * 3 / 2) }
        if f.scratch == nil || f.scratch!.length < size.buildScratchBufferSize { f.scratch = device.makeBuffer(length: size.buildScratchBufferSize * 3 / 2, options: .storageModePrivate) }
        if f.picture == nil || f.picture!.width != Int(input.w) || f.picture!.height != Int(input.h) {
            let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: Int(input.w), height: Int(input.h), mipmapped: false)
            t.usage = [.shaderWrite, .shaderRead]; t.storageMode = .shared
            f.picture = device.makeTexture(descriptor: t)
        }
        guard let s = f.structure, let scratch = f.scratch, let pic = f.picture, let b = cb.makeAccelerationStructureCommandEncoder() else { return nil }
        b.build(accelerationStructure: s, descriptor: desc, scratchBuffer: scratch, scratchBufferOffset: 0)
        b.endEncoding()
        guard let c = cb.makeComputeCommandEncoder() else { return nil }
        c.setComputePipelineState(trace)
        c.setAccelerationStructure(s, bufferIndex: 0)
        for (i, x) in [f.tris, f.mats, f.caps, f.lights, texels, f.face, stencils, f.view].enumerated() { c.setBuffer(x, offset: 0, index: i + 1) }
        c.setTexture(pic, index: 0)
        c.dispatchThreadgroups(MTLSize(width: (pic.width + 7) / 8, height: (pic.height + 7) / 8, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        c.endEncoding()
        return pic
    }

    func draw(_ input: SSInput, to layer: CAMetalLayer) -> Bool {
        guard ready.wait(timeout: .now()) == .success else { return false } // the GPU is busy: leave this frame out
        let f = frames[next]; next = (next + 1) % 3
        guard let cb = queue.makeCommandBuffer(), let pic = encode(input, f, cb), let drawable = layer.nextDrawable() else { ready.signal(); return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        if let r = cb.makeRenderCommandEncoder(descriptor: pass) {
            r.setRenderPipelineState(enlarge); r.setFragmentTexture(pic, index: 0)
            r.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            r.endEncoding()
        }
        cb.present(drawable)
        cb.addCompletedHandler { [ready] _ in ready.signal() }
        cb.commit()
        return true
    }

    /// One frame as a picture, enlarged `zoom` times. Also returns how long the GPU took.
    func still(_ input: SSInput, zoom: Int) -> (CGImage, Double)? {
        guard let cb = queue.makeCommandBuffer(), let pic = encode(input, frames[0], cb) else { return nil }
        cb.commit(); cb.waitUntilCompleted()
        let w = pic.width, h = pic.height
        var small = [UInt32](repeating: 0, count: w * h)
        pic.getBytes(&small, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        var big = [UInt32](repeating: 0, count: w * h * zoom * zoom)
        for y in 0..<h * zoom { for x in 0..<w * zoom { big[y * w * zoom + x] = small[(y / zoom) * w + x / zoom] } }
        let c = CGContext(data: &big, width: w * zoom, height: h * zoom, bitsPerComponent: 8, bytesPerRow: w * zoom * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        return c?.makeImage().map { ($0, (cb.gpuEndTime - cb.gpuStartTime) * 1000) }
    }
}
