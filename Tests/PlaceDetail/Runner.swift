import UIKit

/// 테스트용 앱에서만 기존 시작 화면을 대체한다.
final class SceneDelegate: UIResponder {
  /// 테스트 기기의 창이다.
  var window: UIWindow?
}

/// 별도 시뮬레이터에서 실제 상세 스토리보드와 저장소를 연결한다.
extension SceneDelegate: UIWindowSceneDelegate {
  /// 네트워크 차단 후 상세 화면 검사를 시작한다.
  ///
  /// - Parameters:
  ///   - scene: 현재 테스트 장면이다.
  ///   - session: 테스트 앱의 장면 세션이다.
  ///   - connectionOptions: 장면을 연 시스템 옵션이다.
  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let window = self.window else { return }
    /// 상세를 닫았을 때 돌아갈 빈 화면이다.
    let navigation = UINavigationController(rootViewController: UIViewController())
    window.rootViewController = navigation
    window.makeKeyAndVisible()
    Task {
      /// 이 실행에서만 쓰는 검사 기록이다.
      let checks = IntegrationChecks(navigation: navigation)
      if URLProtocol.registerClass(DetailProtocol.self) {
        do {
          try await checks.run()
        } catch {
          checks.record(false, "검사 오류: \(error)")
        }
      } else {
        checks.record(false, "모의 요청 처리기 등록 실패")
      }
      checks.write("DONE")
    }
  }
}

/// 실패한 항목까지 결과를 남겨 시간 초과와 구별한다.
@MainActor
final class IntegrationChecks {
  /// 실제 화면 전환을 수행할 내비게이션이다.
  let navigation: UINavigationController
  /// 앱 종료 전에도 확인할 수 있는 누적 결과다.
  private var report = ""

  /// 검사할 화면의 내비게이션을 보관한다.
  ///
  /// - Parameter navigation: 시뮬레이터의 테스트 내비게이션이다.
  init(navigation: UINavigationController) {
    self.navigation = navigation
  }

  /// 판정한 결과를 기록한다.
  ///
  /// - Parameters:
  ///   - passed: 예상과 일치하면 참이다.
  ///   - name: 검사한 동작이다.
  func record(_ passed: Bool, _ name: String) {
    self.write((passed ? "PASS " : "FAIL ") + name)
  }

  /// 실행 스크립트가 읽을 수 있도록 매번 결과를 교체한다.
  ///
  /// - Parameter line: 새로 추가할 검사 결과다.
  func write(_ line: String) {
    self.report += line + "\n"
    try! self.report.write(
      to: URL.documentsDirectory.appendingPathComponent("detail.txt"),
      atomically: true,
      encoding: .utf8
    )
  }

  /// 비동기 상태가 바뀔 때까지 최대 5초 동안 기다린다.
  ///
  /// - Parameter ready: 화면이나 요청의 준비 여부를 반환한다.
  /// - Throws: 작업이 취소되거나 제한 시간 내에 준비되지 않으면 실패한다.
  func wait(until ready: () -> Bool) async throws {
    /// 느린 기기에서도 무한 대기를 피하기 위한 마감이다.
    let deadline = ContinuousClock.now + .seconds(5)
    while !ready() {
      guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
      try await Task.sleep(for: .milliseconds(50))
    }
  }
}
