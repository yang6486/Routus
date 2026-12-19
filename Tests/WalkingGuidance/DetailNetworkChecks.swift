import Foundation

/// 검색 전송 검사와 같은 모의 세션으로 상세 요청을 확인한다.
extension Checks {
  /// 모의 응답을 등록하고 실제 상세 통신을 실행한다.
  ///
  /// - Parameters:
  ///   - request: 상세 요청 본문이다.
  ///   - fixture: 반환할 상태와 본문 또는 전송 시작 신호다.
  /// - Returns: 서비스가 검증한 상세 설명이다.
  /// - Throws: 주소 구성이나 통신 또는 검증에 실패하면 발생한다.
  private static func sendDetail(
    _ request: RecommendationDetailRequest,
    fixture: ActivitySearchStub.Exchange
  ) async throws -> RecommendationDetail {
    ActivitySearchStub.exchange.withLock { $0 = fixture }
    /// 외부 연결 없이 요청 본문을 기록하는 임시 세션 설정이다.
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ActivitySearchStub.self]
    /// 이번 전송에만 사용하는 세션이다.
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    guard let url = URL(string: "https://routus.test/demo/places/search"),
      let service = URLSessionRecommendationDetailService(searchEndpoint: url, session: session)
    else { throw Failure(description: "상세 주소 구성 실패") }
    return try await service.detail(request)
  }

  /// 서버 주소의 스테이지와 검색 원문을 그대로 유지해야 한다.
  ///
  /// - Throws: 전송한 주소, 헤더, 요청 본문 또는 상세 응답이 다르면 발생한다.
  static func checkDetailNetwork() async throws {
    /// 숨김 목록과 개인화 동의가 있는 예시다.
    let sample = try SampleRecommendationDetailService(caseID: "comparisonRemoved")
    /// 공통 모델에서 기대하는 응답이다.
    let expected = try await sample.detail(sample.request)
    /// 서명 검증을 위해 공백과 문자 표현을 유지해야 하는 요청이다.
    let request = RecommendationDetailRequest(
      detailContext: .init(summary: #" { "name": "서울+/=" } "#, signature: "sample"),
      placeID: sample.request.placeID,
      activityID: sample.request.activityID,
      hiddenPlaceIDs: sample.request.hiddenPlaceIDs,
      allowPersonalization: true
    )
    /// 실제 서비스가 해석한 응답이다.
    let result = try await self.sendDetail(
      request,
      fixture: .init(data: try JSONEncoder().encode(expected))
    )
    /// 모의 세션에 도달한 최종 HTTP 요청이다.
    let sent = ActivitySearchStub.exchange.withLock { $0 }
    guard let body = sent.body, let message = sent.request else {
      throw Failure(description: "상세 요청 누락")
    }
    try check(message.url?.absoluteString == "https://routus.test/demo/recommendations/detail",
              "상세 경로 오류")
    try check(message.httpMethod == "POST", "요청 메서드 오류")
    try check(message.value(forHTTPHeaderField: "Content-Type") == "application/json", "본문 형식")
    try check(try JSONDecoder().decode(RecommendationDetailRequest.self, from: body) == request,
              "검색 요약 또는 요청 조건 변경")
    try check(result == expected, "상세 응답 불일치")
  }

  /// 잘못된 요청은 차단하고 재시도할 수 있는 응답과 만료를 구분한다.
  ///
  /// - Throws: 요청을 잘못 전송하거나 다른 오류를 반환하면 발생한다.
  static func checkDetailFailures() async throws {
    /// 응답 오류를 확인할 유효한 요청이다.
    let request = try SampleRecommendationDetailService(caseID: "normal").request
    /// 숨겨진 장소는 상세 요청의 대상이 될 수 없다.
    let hidden = RecommendationDetailRequest(
      detailContext: request.detailContext,
      placeID: request.placeID,
      activityID: request.activityID,
      hiddenPlaceIDs: [request.placeID]
    )
    do {
      _ = try await self.sendDetail(hidden, fixture: .init())
      throw Failure(description: "숨긴 장소 전송")
    } catch RecommendationDetailError.invalidRequest {}
    try check(ActivitySearchStub.exchange.withLock { $0.request == nil }, "요청 차단 실패")
    /// 기본 모의 본문은 상세 응답이 아니므로 200에서도 거부해야 한다.
    let cases: [Int: RecommendationDetailError] = [
      200: .invalidResponse, 400: .invalidRequest, 410: .expired, 429: .unavailable,
      503: .unavailable
    ]
    for (status, expected) in cases {
      do {
        _ = try await self.sendDetail(request, fixture: .init(status: status))
        throw Failure(description: "실패 응답 수락")
      } catch let error as RecommendationDetailError {
        try check(error == expected, "상세 오류 분류 실패")
      }
    }
  }

  /// 전송 중 취소는 재시도 오류로 표시하지 않는다.
  ///
  /// - Throws: 세션이 시작되지 않거나 취소가 무시되면 발생한다.
  static func checkDetailCancellation() async throws {
    /// 전송 시작을 감지하는 신호다.
    let (stream, signal) = AsyncStream<Void>.makeStream()
    /// 보류된 상세 응답을 기다리는 작업이다.
    let task = Task {
      try await self.sendDetail(
        SampleRecommendationDetailService(caseID: "normal").request,
        fixture: .init(pending: signal)
      )
    }
    /// 전송이 시작되지 않을 경우 무한 대기를 막는다.
    let timeout = Task {
      try await Task.sleep(for: .seconds(3))
      signal.finish()
    }
    defer { timeout.cancel() }
    /// 실제 전송이 시작된 뒤 취소한다.
    var iterator = stream.makeAsyncIterator()
    guard await iterator.next() != nil else {
      task.cancel()
      throw Failure(description: "전송 시작 시간 초과")
    }
    task.cancel()
    do {
      _ = try await task.value
      throw Failure(description: "상세 전송 취소 실패")
    } catch is CancellationError {}
  }
}
