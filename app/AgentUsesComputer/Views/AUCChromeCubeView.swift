import AppKit
import SceneKit
import SwiftUI

struct AUCNotchCubeAssetMark: View {
    var size: CGFloat
    var opacity: Double = 1
    var spinDuration: TimeInterval = 30

    @State private var isSpinning = false

    var body: some View {
        Image("NotchCube")
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .scaledToFit()
            .frame(width: size, height: size)
            .opacity(opacity)
            .rotationEffect(.degrees(isSpinning ? 360 : 0))
            .animation(.linear(duration: spinDuration).repeatForever(autoreverses: false), value: isSpinning)
            .onAppear {
                isSpinning = true
            }
    }
}

struct AUCChromeCubeMark: View {
    var size: CGFloat
    var spinDuration: TimeInterval = 32
    var glowOpacity: Double = 0.2

    var body: some View {
        ZStack {
            Circle()
                .fill(DesignTokens.Colors.primary.opacity(glowOpacity))
                .frame(width: size, height: size)
                .blur(radius: size * 0.22)

            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: max(1, size * 0.012))
                .frame(width: size * 0.92, height: size * 0.92)

            AUCChromeCubeView(spinDuration: spinDuration)
                .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
    }
}

struct AUCChromeCubeView: NSViewRepresentable {
    var spinDuration: TimeInterval = 32

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.scene = makeScene(spinDuration: spinDuration)
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.rendersContinuously = true
        view.isPlaying = true
        view.allowsCameraControl = false
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {}

    private func makeScene(spinDuration: TimeInterval) -> SCNScene {
        let scene = SCNScene()

        let cameraNode = SCNNode()
        let camera = SCNCamera()
        camera.fieldOfView = 22
        camera.wantsHDR = true
        camera.bloomIntensity = 0.18
        camera.bloomThreshold = 0.6
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0, 5.6)
        scene.rootNode.addChildNode(cameraNode)

        let cube = SCNBox(width: 1.48, height: 1.48, length: 1.48, chamferRadius: 0.18)
        let chrome = SCNMaterial()
        chrome.lightingModel = .physicallyBased
        chrome.diffuse.contents = NSColor(calibratedWhite: 0.93, alpha: 1)
        chrome.metalness.contents = 1.0
        chrome.roughness.contents = 0.08
        chrome.specular.contents = NSColor.white
        chrome.emission.contents = NSColor(calibratedRed: 0.53, green: 0.43, blue: 0.97, alpha: 0.12)
        cube.materials = Array(repeating: chrome, count: 6)

        let cubeNode = SCNNode(geometry: cube)
        cubeNode.eulerAngles = SCNVector3(-0.42, 0.62, 0.14)
        let spin = SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: spinDuration)
        cubeNode.runAction(.repeatForever(spin))
        scene.rootNode.addChildNode(cubeNode)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .omni
        keyLight.light?.intensity = 2200
        keyLight.light?.color = NSColor.white
        keyLight.position = SCNVector3(2.8, 3.1, 5.0)
        scene.rootNode.addChildNode(keyLight)

        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .omni
        fillLight.light?.intensity = 700
        fillLight.light?.color = NSColor(calibratedWhite: 0.82, alpha: 1)
        fillLight.position = SCNVector3(-3.2, -1.0, 3.2)
        scene.rootNode.addChildNode(fillLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.intensity = 950
        rimLight.light?.color = NSColor(calibratedRed: 0.76, green: 0.73, blue: 1.0, alpha: 1)
        rimLight.eulerAngles = SCNVector3(-0.28, -0.92, 0)
        scene.rootNode.addChildNode(rimLight)

        let ambientLight = SCNNode()
        ambientLight.light = SCNLight()
        ambientLight.light?.type = .ambient
        ambientLight.light?.intensity = 180
        ambientLight.light?.color = NSColor(calibratedWhite: 0.28, alpha: 1)
        scene.rootNode.addChildNode(ambientLight)

        return scene
    }
}
