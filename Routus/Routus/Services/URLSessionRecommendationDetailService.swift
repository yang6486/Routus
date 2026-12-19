import Foundation

/// 기존 검색 주소의 서버와 배포 경로를 그대로 사용해 상세 설명을 요청한다.
struct URLSessionRecommendationDetailService: RecommendationDetailService {
  /// 검색과 같은 서버의 상세 설명 주소다.
  private let endpoint: URL
  /// HTTP 전송과 취소를 담당한다.
  private let session: URLSession

  /// 검색 주소에서 마지막 두 경로만 상세 API 경로로 바꾼다.
  ///
  /// - Parameters:
  ///   - searchEndpoint: 앱에 설정한 HTTPS 장소 검색 주소다.
  ///   - session: 실제 통신 또는 테스트용 세션이다.
  init?(searchEndpoint: URL, session: URLSession = .shared) {
    guard searchEndpoint.scheme?.lowercased() == "https", searchEndpoint.host != nil,
      searchEndpoint.pathComponents.suffix(2) == ["places", "search"],
      searchEndpoint.query == nil, searchEndpoint.fragment == nil else { return nil }
    self.endpoint = searchEndpoint.deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("recommendations").appendingPathComponent("detail")
    self.session = session
  }

  /// 서버가 발급한 요약 문자열을 변경하지 않고 선택한 활동의 설명을 조회한다.
  ///
  /// - Parameter request: 검색 요약과 현재 선택, 숨김 및 동의 상태다.
  /// - Returns: 요청 대상과 일치하는 상세 설명이다.
  /// - Throws: 요청 오류, 만료, 응답 오류, 일시적 실패 또는 취소를 전달한다.
  func detail(_ request: RecommendationDetailRequest) async throws -> RecommendationDetail {
    try Task.checkCancellation()
    /// 공백으로만 구성된 식별자나 누락된 서명은 서버로 보내지 않는다.
    let fields = [
      request.placeID, request.activityID, request.detailContext.summary,
      request.detailContext.signature
    ] + request.hiddenPlaceIDs
    guard fields.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
      !request.hiddenPlaceIDs.contains(request.placeID) else {
      throw RecommendationDetailError.invalidRequest
    }

    /// 재사용은 현재 검색의 메모리 캐시에서만 처리한다.
    var message = URLRequest(url: self.endpoint, cachePolicy: .reloadIgnoringLocalCacheData)
    message.httpMethod = "POST"
    message.setValue("application/json", forHTTPHeaderField: "Content-Type")
    message.setValue("no-store", forHTTPHeaderField: "Cache-Control")
    message.httpBody = try JSONEncoder().encode(request)
    do {
      /// 상세 API의 상태와 본문을 공통 모델로 검증한다.
      let (data, response) = try await self.session.data(for: message)
      try Task.checkCancellation()
      guard let http = response as? HTTPURLResponse else {
        throw RecommendationDetailError.invalidResponse
      }
      return try RecommendationDetail.decode(status: http.statusCode, data: data, for: request)
    } catch let error as RecommendationDetailError {
      throw error
    } catch {
      if Task.isCancelled || (error as? URLError)?.code == .cancelled {
        throw CancellationError()
      }
      throw RecommendationDetailError.unavailable
    }
  }
}
