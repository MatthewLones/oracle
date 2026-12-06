// Render the app's actual Metal orb on opaque white, at Apple's 1024px icon size.
// Run from the repository root: swift Scripts/generate_orb_icon.swift
import Foundation
import Metal
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let sourceURL = root.appending(path: "MyApp/Features/Oracle/OracleVoiceOrb.metal")
let shader = try String(contentsOf: sourceURL, encoding: .utf8).replacingOccurrences(of: "[[ stitchable ]]", with: "")
let kernel = """
kernel void icon(texture2d<float, access::write> output [[texture(0)]], uint2 pixel [[thread_position_in_grid]]) {
  if (pixel.x >= 1024 || pixel.y >= 1024) return;
  float2 local = float2(pixel) - 60.0;
  half4 orb = oracleVoiceOrb(local, half4(1.0), float2(904.0), 2.7, 0.0, 0.0);
  float alpha = (local.x >= 0 && local.y >= 0 && local.x < 904 && local.y < 904) ? float(orb.a) : 0.0;
  output.write(float4(mix(float3(1.0), float3(orb.rgb), alpha), 1.0), pixel);
}
"""
let device = MTLCreateSystemDefaultDevice()!
let library = try device.makeLibrary(source: shader + kernel, options: nil)
let pipeline = try device.makeComputePipelineState(function: library.makeFunction(name: "icon")!)
let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1024, height: 1024, mipmapped: false)
descriptor.usage = .shaderWrite; descriptor.storageMode = .shared
let texture = device.makeTexture(descriptor: descriptor)!
let command = device.makeCommandQueue()!.makeCommandBuffer()!
let encoder = command.makeComputeCommandEncoder()!
encoder.setComputePipelineState(pipeline); encoder.setTexture(texture, index: 0)
encoder.dispatchThreads(MTLSize(width: 1024, height: 1024, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
encoder.endEncoding(); command.commit(); command.waitUntilCompleted()
if let error = command.error { throw error }
var pixels = [UInt8](repeating: 0, count: 1024 * 1024 * 4)
texture.getBytes(&pixels, bytesPerRow: 4096, from: MTLRegionMake2D(0, 0, 1024, 1024), mipmapLevel: 0)
let data = Data(pixels)
let image = CGImage(width: 1024, height: 1024, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4096,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                    provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
let destination = root.appending(path: "MyApp/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let writer = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(writer, image, nil)
guard CGImageDestinationFinalize(writer) else { fatalError("Could not write app icon") }
print("Rendered the Oracle orb icon on white.")
