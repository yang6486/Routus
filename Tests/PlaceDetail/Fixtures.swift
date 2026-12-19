import UIKit

/// 임시 앱 전용 값이다. 실제 키 파일은 테스트 빌드에 포함하지 않는다.
nonisolated enum KakaoAPIKey {
  /// 실제 지도 엔진을 시작하지 않는다.
  static let nativeAppKey = ""
  /// 정적 지도 요청은 아래 모의 응답으로만 전달한다.
  static let restAPIKey = "offline-test"
}

/// 첫 요청은 실패시키고 재시도는 화면이 닫힐 때까지 보류한다.
final class DetailProtocol: URLProtocol {
  /// 요청 종류별 호출 횟수다.
  @MainActor static var requests: [String: Int] = [:]
  /// 재시도 중 실제로 취소된 경로다.
  @MainActor static var stopped: Set<String> = []

  /// 외부 서버로 나가는 HTTP 요청을 가로챈다.
  ///
  /// - Parameter request: 앱에서 시작한 요청이다.
  /// - Returns: 네트워크 요청이면 참이다.
  override class func canInit(with request: URLRequest) -> Bool {
    return ["https", "http"].contains(request.url?.scheme)
  }

  /// 요청을 변경하지 않는다.
  ///
  /// - Parameter request: 원본 요청이다.
  /// - Returns: 전달받은 요청이다.
  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    return request
  }

  /// 사진과 지도 요청의 재시도 여부를 경로별로 기록한다.
  override func startLoading() {
    Task { @MainActor in
      /// 실제 API 주소나 사용자 검색어를 기록하지 않는다.
      let path = self.request.url?.path ?? ""
      Self.requests[path, default: 0] += 1
      guard Self.requests[path] != 2 else { return }
      self.client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
  }

  /// 완료되지 않은 재시도가 취소되면 해당 경로를 기록한다.
  override func stopLoading() {
    Task { @MainActor in
      /// 중단된 요청의 경로다.
      let path = self.request.url?.path ?? ""
      Self.stopped.insert(path)
    }
  }
}

/// 추천 지도에서 오류와 무응답을 직접 재현하는 지도 대역이다.
final class DetailMap: MapDisplaying {
  /// 지도 이벤트를 받을 상세 화면이다.
  weak var delegate: MapDisplayingDelegate?
  /// 확대를 사용하지 않는 테스트 범위다.
  let zoomRange = 0...0
  /// 마지막으로 전달받은 지도 내용이다.
  var content = MapContent()
  /// 화면을 나갈 때 지도 일시정지를 확인한다.
  var active = false

  /// 실제 지도는 그리지 않는다.
  ///
  /// - Parameter view: 미니 지도 컨테이너다.
  func attach(to view: UIView) {}

  /// 표시할 마커를 보관한다.
  ///
  /// - Parameter content: 지도 표시 정보다.
  func apply(_ content: MapContent) {
    self.content = content
  }

  /// 활성 상태를 기록한다.
  ///
  /// - Parameter isActive: 지도를 표시 중이면 참이다.
  func setActive(_ isActive: Bool) {
    self.active = isActive
  }

  /// 카메라 이동은 생략한다.
  ///
  /// - Parameters:
  ///   - camera: 목표 위치다.
  ///   - animated: 애니메이션 여부다.
  func moveCamera(to camera: MapCamera, animated: Bool) {}

  /// 경로 맞춤은 생략한다.
  ///
  /// - Parameter viewport: 표시할 경로 영역이다.
  func fit(_ viewport: WalkingViewport) {}
}
