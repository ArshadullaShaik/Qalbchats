import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private let cover = UIView()

  override func sceneWillResignActive(_ scene: UIScene) {
    if let window = window {
      cover.frame = window.bounds
      cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      cover.backgroundColor = .systemBackground
      window.addSubview(cover)
    }
    super.sceneWillResignActive(scene)
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    cover.removeFromSuperview()
  }
}
