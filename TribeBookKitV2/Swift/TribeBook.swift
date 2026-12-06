// TribeBook — iOS 18+ SwiftUI + RealityKit prototype. No AR camera or third-party SDK.
// Add TribeBook.usdz to Copy Bundle Resources. See README for integration and QA.
import SwiftUI
import UIKit
import RealityKit
import Combine
import simd
import QuartzCore

struct TribeBookPerson: Identifiable {
    let id: String
    var name: String
    var photo: UIImage? = nil           // Already downloaded/downsampled by your app.
    var coverColor: UIColor = UIColor(red: 201/255, green: 189/255, blue: 172/255, alpha: 1)
    var photoRevision: String = "0"    // Change when the portrait changes.
    var cacheKey: String { "\(id)|\(name)|\(coverColor)|\(photoRevision)" }
}

// All visual parameters derive from one scalar. No separately running drawer animation.
struct TribeBookPose {
    var progress: CGFloat = 0
    var yaw: Float = 0.43
    var pitch: Float = 0.31
    static func unit(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
    static func smooth(_ x: CGFloat) -> CGFloat { let t = unit(x); return t*t*(3-2*t) }
    var alignment: Float { Float(Self.smooth(progress / 0.30)) }
    var hingeRadians: Float { -Float.pi * 0.84 * Float(Self.smooth((progress - 0.13)/0.58)) }
    var drawerProgress: CGFloat { Self.smooth((progress - 0.22) / 0.78) }
    // Approach the screen, then dissolve behind the native profile. Same progress in reverse.
    var bookOpacity: Double { Double(1 - Self.smooth((progress - 0.38)/0.48)) }
    var approach: Float { Float(Self.smooth((progress - 0.08)/0.70)) }
    var orientation: simd_quatf {
        simd_quatf(angle: yaw * (1-alignment), axis: [0,1,0]) *
        simd_quatf(angle: pitch * (1-alignment), axis: [1,0,0])
    }
}

@MainActor final class TribeBookMotion: NSObject, ObservableObject {
    @Published private(set) var pose = TribeBookPose()
    private var displayLink: CADisplayLink?
    private var from: CGFloat = 0, target: CGFloat = 0
    private var started: CFTimeInterval = 0, duration: CFTimeInterval = 0
    private var shouldHaptic = false
    var isAnimating: Bool { displayLink != nil }

    func orbit(yaw: Float, pitch: Float) {
        guard pose.progress == 0, !isAnimating else { return }
        var next = pose
        next.yaw = atan2(sin(yaw), cos(yaw)) // shortest path to front from any yaw
        next.pitch = min(1.15, max(-1.15, pitch))
        pose = next
    }
    func stop() { displayLink?.invalidate(); displayLink = nil; shouldHaptic = false }
    func scrub(_ progress: CGFloat) {
        stop(); setProgress(progress)
    }
    private func setProgress(_ p: CGFloat) {
        var next = pose; next.progress = TribeBookPose.unit(p); pose = next
    }
    func settle(open: Bool, reducedMotion: Bool = false) {
        stop()
        let end: CGFloat = open ? 1 : 0
        let remaining = abs(end - pose.progress)
        guard remaining > 0.0001 else { return }
        if reducedMotion { setProgress(end); return }
        from = pose.progress; target = end
        started = CACurrentMediaTime()
        duration = max(0.12, (open ? 0.58 : 0.46) * Double(remaining))
        shouldHaptic = !open
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        displayLink = link; link.add(to: .main, forMode: .common)
    }
    @objc private func tick(_ link: CADisplayLink) {
        let t = min(1, max(0, (link.timestamp - started)/duration))
        // Gentle S-curve, exactly reversible and without an overshoot.
        let e = CGFloat(t*t*(3-2*t))
        setProgress(from + (target-from)*e)
        if t >= 1 {
            let haptic = shouldHaptic
            stop()
            if haptic { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.65) }
        }
    }
}

@MainActor enum TribeCoverTexture {
    static func make(_ person: TribeBookPerson, height: Int = 1024) -> UIImage {
        let size = CGSize(width: CGFloat(height)*0.75, height: CGFloat(height))
        let w = size.width, h = size.height
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            person.coverColor.setFill(); cg.fill(CGRect(origin: .zero, size: size))
            let center = CGPoint(x:w/2,y:h*0.355), radius=w*0.224
            let frame = CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2)
            // The rim is geometry now; do not bake a false specular border.
            let inner = frame.insetBy(dx:w*0.016,dy:w*0.016)
            cg.saveGState(); cg.addEllipse(in:inner); cg.clip()
            if let photo = person.photo, photo.size.width > 0, photo.size.height > 0 {
                let scale = max(inner.width/photo.size.width,inner.height/photo.size.height)
                let pw=photo.size.width*scale, ph=photo.size.height*scale
                photo.draw(in:CGRect(x:inner.midX-pw/2,y:inner.midY-ph/2,width:pw,height:ph))
            } else {
                UIColor(red:0.88,green:0.87,blue:0.81,alpha:1).setFill(); cg.fill(inner)
                let initials = person.name.split(separator:" ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
                draw(initials, x:center.x, y:center.y, font:.systemFont(ofSize:w*0.14,weight:.medium), color:mix(person.coverColor,.black,0.28))
            }
            cg.restoreGState()
            cg.saveGState(); cg.clip(to:CGRect(x:w*0.10,y:h*0.53,width:w*0.80,height:h*0.22))
            stamp(person.name,w:w,h:h,color:mix(person.coverColor,.black,0.14))
            cg.restoreGState()
        }
    }
    private static func stamp(_ name:String,w:CGFloat,h:CGFloat,color:UIColor) {
        let name=name.trimmingCharacters(in:.whitespacesAndNewlines)
        var pt=w*0.11
        func face(_ s:CGFloat)->UIFont { UIFont(name:"Georgia",size:s) ?? .systemFont(ofSize:s,weight:.medium) }
        while pt>w*0.036 && (name as NSString).size(withAttributes:[.font:face(pt)]).width>w*0.78 { pt-=2 }
        draw(name,x:w/2,y:h*0.635,font:face(pt),color:color)
    }
    // Generate a new tangent-space normal texture only when the person/name changes.
    // Mask rasterization uses UIKit; the height field / finite differences run off-main.
    static func makeNormal(_ person:TribeBookPerson,height:Int=1024) async throws -> CGImage {
        let w=height*3/4, h=height, size=CGSize(width:w,height:h)
        let format=UIGraphicsImageRendererFormat(); format.scale=1; format.opaque=true
        let mask=UIGraphicsImageRenderer(size:size,format:format).image { ctx in
            UIColor.black.setFill(); ctx.cgContext.fill(CGRect(origin:.zero,size:size))
            ctx.cgContext.clip(to:CGRect(x:CGFloat(w)*0.10,y:CGFloat(h)*0.53,width:CGFloat(w)*0.80,height:CGFloat(h)*0.22))
            stamp(person.name,w:CGFloat(w),h:CGFloat(h),color:.white)
        }
        guard let source=mask.cgImage else { throw TribeBookRenderer.BookLoadError.invalidTexture }
        var gray=[UInt8](repeating:0,count:w*h)
        let ok=gray.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(source,in:CGRect(origin:.zero,size:size)); return true
        }
        guard ok else { throw TribeBookRenderer.BookLoadError.invalidTexture }
        let maskBytes=gray
        let result=await Task.detached(priority:.userInitiated) { () -> Data in
            // Blur the name mask to create a smooth pressed leather bevel.
            let weights:[Float]=[1,4,6,4,1]
            var temp=[Float](repeating:0,count:w*h), field=temp
            for y in 0..<h { for x in 0..<w {
                var sum:Float=0; for i in -2...2 { sum += weights[i+2]*Float(maskBytes[y*w+min(w-1,max(0,x+i))]) }
                temp[y*w+x]=sum/(16*255)
            }}
            // Deterministic, low-amplitude multi-scale grain, no per-frame work.
            func hash(_ x:Int,_ y:Int)->Float {
                var k=UInt32(truncatingIfNeeded:x &* 73856093 ^ y &* 19349663)
                k ^= k >> 16; k = k &* 0x7feb352d; k ^= k >> 15
                return Float(k & 65535)/65535 - 0.5
            }
            func noise(_ x:Int,_ y:Int,_ step:Int)->Float {
                let a=x/step,b=y/step, u=Float(x%step)/Float(step),v=Float(y%step)/Float(step)
                let sx=u*u*(3-2*u),sy=v*v*(3-2*v)
                let low=hash(a,b)*(1-sx)+hash(a+1,b)*sx, high=hash(a,b+1)*(1-sx)+hash(a+1,b+1)*sx
                return low*(1-sy)+high*sy
            }
            let r=Float(w)*0.224, cx=Float(w)*0.5,cy=Float(h)*0.355
            for y in 0..<h { for x in 0..<w {
                var sum:Float=0; for i in -2...2 { sum += weights[i+2]*temp[min(h-1,max(0,y+i))*w+x] }
                let dx=Float(x)-cx,dy=Float(y)-cy
                let outside=min(1,max(0,(sqrt(dx*dx+dy*dy)-r+5)/4))
                field[y*w+x] = outside*(0.18*noise(x,y,3)+0.09*noise(x,y,9))-3.0*sum/16
            }}
            var rgba=[UInt8](repeating:255,count:w*h*4)
            func byte(_ v:Float)->UInt8 { UInt8(min(255,max(0,(v*0.5+0.5)*255+0.5))) }
            for y in 0..<h { for x in 0..<w {
                let dx=(field[y*w+min(w-1,x+1)]-field[y*w+max(0,x-1)])*0.5
                let dy=(field[min(h-1,y+1)*w+x]-field[max(0,y-1)*w+x])*0.5
                let inv:Float=1/sqrt(1+dx*dx+dy*dy); let i=(y*w+x)*4
                rgba[i]=byte(-dx*inv);rgba[i+1]=byte(dy*inv);rgba[i+2]=byte(inv)
            }}
            return Data(rgba)
        }.value
        try Task.checkCancellation()
        guard let provider=CGDataProvider(data:result as CFData),let cg=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else { throw TribeBookRenderer.BookLoadError.invalidTexture }
        return cg
    }
    private static func draw(_ string:String,x:CGFloat,y:CGFloat,font:UIFont,color:UIColor) {
        let a:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:color]
        let s=(string as NSString).size(withAttributes:a)
        (string as NSString).draw(at:CGPoint(x:x-s.width/2,y:y-s.height/2),withAttributes:a)
    }
    static func mix(_ a:UIColor,_ b:UIColor,_ t:CGFloat)->UIColor {
        var ar:CGFloat=0,ag:CGFloat=0,ab:CGFloat=0,aa:CGFloat=0,br:CGFloat=0,bg:CGFloat=0,bb:CGFloat=0,ba:CGFloat=0
        guard a.getRed(&ar,green:&ag,blue:&ab,alpha:&aa),b.getRed(&br,green:&bg,blue:&bb,alpha:&ba) else { return a }
        return UIColor(red:ar+(br-ar)*t,green:ag+(bg-ag)*t,blue:ab+(bb-ab)*t,alpha:1)
    }
}

// One live scene per selected profile. Keep this view out of LazyVGrid cells.
@MainActor struct TribeBookRenderer: UIViewRepresentable {
    let person: TribeBookPerson
    let pose: TribeBookPose
    var background: UIColor
    var onLoad: (Result<Void,Error>)->Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context:Context) -> ARView {
        let view = ARView(frame:.zero,cameraMode:.nonAR,automaticallyConfigureSession:false)
        view.environment.background = .color(background)
        let anchor = AnchorEntity(world: SIMD3<Float>(0,0,0)); view.scene.addAnchor(anchor)
        let camera = PerspectiveCamera(); camera.camera.fieldOfViewInDegrees = 40
        camera.look(at:[0,0,0],from:[0,0,0.70],relativeTo:nil); anchor.addChild(camera)
        let key = DirectionalLight(); key.light.intensity = 1350
        key.look(at:[0,0,0],from:[-0.6,0.85,1.1],relativeTo:nil); anchor.addChild(key)
        let fill = DirectionalLight(); fill.light.intensity = 450
        fill.look(at:[0,0,0],from:[0.65,-0.35,0.8],relativeTo:nil); anchor.addChild(fill)
        let rim = DirectionalLight(); rim.light.intensity = 550
        rim.look(at:[0,0,0],from:[0.5,0.7,-0.7],relativeTo:nil); anchor.addChild(rim)
        context.coordinator.anchor = anchor
        context.coordinator.lightingTask = Task { @MainActor [weak view, weak key, weak fill, weak rim] in
            // Xcode compiles TribeStudio.skybox into an environment resource.
            if let env = try? await EnvironmentResource(named:"TribeStudio",in:.main), !Task.isCancelled {
                view?.environment.lighting.resource = env
                view?.environment.lighting.intensityExponent = 0
                key?.light.intensity=650; fill?.light.intensity=180; rim?.light.intensity=300
            }
        }
        return view
    }
    func updateUIView(_ view:ARView,context:Context) {
        view.environment.background = .color(background)
        let c=context.coordinator
        c.pose=pose; c.onLoad=onLoad; c.load(person); c.apply()
        // Fully hidden by native screen at p=1. Do not assume hiding guarantees GPU suspension.
        view.isHidden = pose.progress >= 0.9999
    }
    static func dismantleUIView(_ uiView:ARView,coordinator:Coordinator) { coordinator.cancel() }

    @MainActor final class Coordinator {
        var anchor:AnchorEntity?
        var root:Entity?, hinge:Entity?
        var pose=TribeBookPose()
        var onLoad:((Result<Void,Error>)->Void)?
        var lightingTask:Task<Void,Never>?
        private var key:String?, task:Task<Void,Never>?
        func cancel() { lightingTask?.cancel(); lightingTask=nil; task?.cancel(); task=nil; root?.removeFromParent(); root=nil; hinge=nil; key=nil; onLoad=nil }
        func load(_ person:TribeBookPerson) {
            guard key != person.cacheKey else { return }
            key=person.cacheKey; task?.cancel(); root?.removeFromParent();root=nil;hinge=nil
            task=Task { @MainActor [weak self] in
                do {
                    let model = try await Entity(named:"TribeBook",in:.main)
                    try Task.checkCancellation()
                    guard let h=model.findEntity(named:"FrontHinge"),
                          let face=model.findEntity(named:"FrontCover"),
                          let back=model.findEntity(named:"BackCover"),
                          let spine=model.findEntity(named:"Spine") else { throw BookLoadError.missingParts }
                    let image=TribeCoverTexture.make(person)
                    guard let cg=image.cgImage else { throw BookLoadError.invalidTexture }
                    let texture = try await TextureResource.generate(from:cg,named:"tribe-cover-\(person.id)-\(person.photoRevision)",options:.init(semantic:.color))
                    let normalCG = try await TribeCoverTexture.makeNormal(person)
                    let normal = try await TextureResource.generate(from:normalCG,named:"tribe-normal-\(person.cacheKey)",options:.init(semantic:.normal))
                    try Task.checkCancellation()
                    var surface=PhysicallyBasedMaterial()
                    surface.baseColor = .init(texture:.init(texture)); surface.roughness = .init(floatLiteral:0.76)
                    surface.normal = .init(texture:.init(normal))
                    surface.metallic = .init(floatLiteral:0)
                    guard Self.paint(face,material:surface),Self.tint(back,color:person.coverColor),Self.tint(spine,color:person.coverColor) else { throw BookLoadError.missingParts }
                    guard let self, !Task.isCancelled else { return }
                    self.root=model; self.hinge=h; self.anchor?.addChild(model); self.apply();self.onLoad?(.success(()))
                } catch {
                    guard let self, !Task.isCancelled else { return };self.onLoad?(.failure(error))
                }
            }
        }
        private static func paint(_ entity:Entity,material:any RealityKit.Material)->Bool {
            if var component=entity.components[ModelComponent.self] {
                component.materials=component.materials.map { _ in material };entity.components.set(component);return true
            }
            var found=false
            for child in entity.children { if paint(child,material:material) { found=true } };return found
        }
        private static func tint(_ entity:Entity,color:UIColor)->Bool {
            if var component=entity.components[ModelComponent.self] {
                component.materials=component.materials.map { material in
                    var m=(material as? PhysicallyBasedMaterial) ?? PhysicallyBasedMaterial()
                    m.baseColor = .init(tint:color);m.roughness = .init(floatLiteral:0.76);m.metallic = .init(floatLiteral:0)
                    return m as any RealityKit.Material
                }
                entity.components.set(component);return true
            }
            var found=false;for child in entity.children { if tint(child,color:color) { found=true } };return found
        }
        func apply() {
            root?.orientation=pose.orientation
            root?.position=[-pose.approach*0.020,0,pose.approach*0.055]
            root?.scale = SIMD3<Float>(repeating:1+pose.approach*0.11)
            hinge?.orientation=simd_quatf(angle:pose.hingeRadians,axis:[0,1,0])
        }
    }
    enum BookLoadError:LocalizedError {
        case missingParts,invalidTexture
        var errorDescription:String? { self == .missingParts ? "Book model is missing its named articulation or mesh parts." : "Could not create the personalized cover." }
    }
}

// This wrapper owns the transition; profileContent is your existing native scroll view.
// Usage: TribeBookStage(person: friend) { YourProfileView(friend: friend) }
@MainActor struct TribeBookStage<ProfileContent:View>:View {
    let person:TribeBookPerson
    var autoOpen:Bool
    @ViewBuilder let profileContent:()->ProfileContent
    @StateObject private var motion=TribeBookMotion()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loaded=false
    @State private var loadError:String?
    @State private var orbitStart:TribeBookPose?
    @State private var dragStart:CGFloat?
    private let backdrop=UIColor(red:0.95,green:0.93,blue:0.89,alpha:1)
    init(person:TribeBookPerson,autoOpen:Bool=false,@ViewBuilder profileContent:@escaping ()->ProfileContent) {
        self.person=person;self.autoOpen=autoOpen;self.profileContent=profileContent
    }
    var body:some View {
        GeometryReader { geometry in
            let width=max(1,geometry.size.width)
            let progress=motion.pose.progress
            let panel=motion.pose.drawerProgress
            ZStack(alignment:.leading) {
                Color(uiColor:backdrop)
                TribeBookRenderer(person:person,pose:motion.pose,background:backdrop) { result in
                    switch result {
                    case .success: loaded=true; loadError=nil
                        if autoOpen && motion.pose.progress == 0 { motion.settle(open:true,reducedMotion:reduceMotion) }
                    case .failure(let error): loadError=error.localizedDescription
                    }
                }
                .opacity(motion.pose.bookOpacity)
                .accessibilityHidden(true)
                if progress == 0 {
                    if loaded {
                        Color.clear.contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance:7)
                                .onChanged { value in
                                    if orbitStart == nil { orbitStart=motion.pose }
                                    guard let start=orbitStart else { return }
                                    motion.orbit(yaw:start.yaw+Float(value.translation.width)*0.012,
                                                 pitch:start.pitch+Float(value.translation.height)*0.010)
                                }.onEnded { _ in orbitStart=nil })
                            .onTapGesture { motion.settle(open:true,reducedMotion:reduceMotion) }
                            .accessibilityLabel("Open \(person.name)'s book")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { motion.settle(open:true,reducedMotion:reduceMotion) }
                        VStack { Spacer(); Text("Drag to explore · Tap to open").font(.caption).foregroundStyle(.secondary).padding(.bottom,30) }.allowsHitTesting(false)
                    } else if let loadError {
                        VStack(spacing:12) { Text("Could not load book").font(.headline);Text(loadError).font(.caption); Button("Read profile") { motion.settle(open:true,reducedMotion:true) } }.padding().frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else { ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity) }
                }
                // Keep native content alive while transitioning; its own scrolling and accessibility remain intact.
                VStack(spacing:0) {
                    HStack {
                        Button { motion.settle(open:false,reducedMotion:reduceMotion) } label: {
                            Label("Close",systemImage:"chevron.left").font(.body.weight(.medium))
                        }.padding(.vertical,14).padding(.horizontal,20)
                        Spacer()
                    }
                    profileContent().frame(maxWidth:.infinity,maxHeight:.infinity)
                }
                .frame(width:width,height:geometry.size.height)
                .background(Color(uiColor:backdrop))
                .overlay(alignment:.leading) {
                    // Edge-only interactive dismissal, leaving vertical scrolling untouched.
                    Color.clear.frame(width:24).contentShape(Rectangle()).gesture(DragGesture(minimumDistance:6)
                        .onChanged { v in
                            if dragStart == nil { dragStart=motion.pose.progress; motion.stop() }
                            let initial=dragStart ?? 1
                            let fraction=max(0,v.translation.width/width)
                            motion.scrub(initial-fraction)
                        }
                        .onEnded { v in
                            let projected=v.predictedEndTranslation.width/width
                            let close=projected>0.30 || motion.pose.drawerProgress<0.60
                            dragStart=nil;motion.settle(open:!close,reducedMotion:reduceMotion)
                        })
                }
                .offset(x:width*(1-panel))
                .allowsHitTesting(progress>0.96 || dragStart != nil)
                .accessibilityHidden(progress<0.98)
            }
            .clipped()
        }
        .onDisappear { motion.stop() }
    }
}

// Small proof-of-integration screen. Replace this profile and image with Tribe's data.
@MainActor struct TribeBookDemo:View {
    var body:some View {
        TribeBookStage(person:.init(id:"sample",name:"Olivia",photo:UIImage(named:"sample_portrait"))) {
            ScrollView {
                VStack(alignment:.leading,spacing:22) {
                    Text("Olivia").font(.system(size:42,weight:.regular,design:.serif))
                    Text("A little about me").font(.headline)
                    Text("Curious by nature. Happiest outdoors, with good company and nowhere in particular to be.").font(.body)
                    Divider()
                    Text("My favourite things").font(.headline)
                    Text("Good coffee, long walks and conversations that go on a little longer than expected.")
                    Spacer(minLength:180)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(24)
            }
        }
    }
}
