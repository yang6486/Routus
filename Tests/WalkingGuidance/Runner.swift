import Foundation

/// 검증 조건이 맞지 않을 때 출력할 실패 정보다.
nonisolated struct Failure: Error, CustomStringConvertible {
  /// 실패한 조건이나 응답 대기 상황이다.
  let description: String
}

/// 한 항목의 실패를 기록하되 다음 항목은 계속 실행하도록 한다.
///
/// - Parameters:
///   - condition: 기대한 동작이 성립하는지 나타낸다.
///   - message: 실패 시 확인할 동작이다.
///   - file: 호출한 파일 이름이다.
///   - line: 호출한 줄 번호다.
/// - Throws: 조건이 거짓이면 검사 위치와 이유를 전달한다.
func check(
  _ condition: Bool,
  _ message: String,
  file: String = #fileID,
  line: Int = #line
) throws {
  guard condition else {
    throw Failure(description: "\(file):\(line) \(message)")
  }
}

/// 도보 안내 검사를 차례로 실행하고 결과를 집계한다.
@main
struct Runner {
  /// 검사 시간을 밀리초로 표시한다.
  ///
  /// - Parameter start: 검사를 시작한 시각이다.
  /// - Returns: 밀리초로 환산한 경과 시간이다.
  static func elapsed(_ start: ContinuousClock.Instant) -> String {
    /// 초와 10의 마이너스 18승 초로 나뉜 경과 시간이다.
    let parts = start.duration(to: .now).components
    /// 두 시간 단위를 밀리초로 합산한 값이다.
    let milliseconds = Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    return String(format: "%.3f ms", milliseconds)
  }

  /// 검사 결과와 소요 시간을 출력하고 실패가 있으면 오류 코드로 종료한다.
  static func main() async {
    /// 전체 검사 시작 시각이다.
    let start = ContinuousClock.now
    /// 검사를 통과하지 못한 항목 수다.
    var failed = 0

    /// 개별적으로 실행할 검사 이름과 동작이다.
    let cases: [(String, () async throws -> Void)] = [
      ("모의 이동·일시 정지·이탈·복귀·도착·초기화", Checks.checkSimulationControls),
      ("현장 검증 기록과 위치 정보 제외", Checks.checkDebugRecording),
      ("도착·안내 종료 시 기록 마감", Checks.checkDebugStop),
      ("핀과 도로 간격이 있는 경로 진행률", Checks.checkPinnedProgress),
      ("모의 50m 보행 기록과 도착", Checks.checkShortReplay),
      ("회전 순서와 구간 거리, 제공된 안내 우선 적용", Checks.checkTurns),
      ("성수역 가상 장소별 표시선과 지도 여백", Checks.checkDemoPlaces),
      ("성수역 근거리 표시선과 1km 확대 경계", Checks.checkNearbyRoute),
      ("초근거리와 동일 지점의 지도 표시 범위", Checks.checkShortViewport),
      ("출발 화살표의 첫 보행 방향", Checks.checkDepartureBearing),
      ("우회 경로 원본 보존과 화면 크기 변경", Checks.checkDetour),
      ("소담 디저트 바 출발 실선과 도착 점선", Checks.checkDessertBarDeparture),
      ("출발 핀 뒤의 도로와 교차로 연결", Checks.checkOverlappingRoad),
      ("핀과 경로 사이의 보조선 표시 조건", Checks.checkConnections),
      ("여덟 방향의 경로와 상하단 여백", Checks.checkViewport),
      ("위치 오차와 이탈 후 복귀", Checks.checkAccuracy),
      ("위치 반영과 도착 정확도 경계", Checks.checkFixAccuracy),
      ("이탈 거리 경계와 복귀", Checks.checkDeviationLimit),
      ("도착 직선거리와 도보 거리, 시간 경계", Checks.checkArrivalLimits),
      ("위치 튐과 수신 중단 후 복구", Checks.checkTrackingRecovery),
      ("세 검색의 공통 기준과 내 위치 복귀", Checks.checkBrowsingLocation),
      ("위치 미확인 시 검색 보류와 지역 선택", Checks.checkSearchWithoutLocation),
      ("지도 확대 범위와 검색 상태 유지", Checks.checkMapZoom),
      ("도착 시간 경계와 중복 좌표", Checks.checkArrival),
      ("장소 상세 누락 정보와 근사 좌표", Checks.checkMissing),
      ("장소 평점, 가격, 직선거리와 목적지", Checks.checkDetails),
      ("대중교통 승하차 지점과 핀 점선", Checks.checkTransitConnections),
      ("자전거 출발 핀 뒤의 중복 구간과 교차로", Checks.checkBicycleDeparture),
      ("대중교통 노선 선택과 환승 요금", Checks.checkTransitOptions),
      ("대중교통 결과 없음과 좌표 누락", Checks.checkTransitFailure),
      ("자동차 안내별 방향 아이콘", Checks.checkDrivingSymbols),
      ("자동차 상세 중복 출발지 생략", Checks.checkDrivingDeparture),
      ("자동차 도로 연결과 요금", Checks.checkDrivingResponse),
      ("자동차 탐색 실패와 잘못된 좌표", Checks.checkDrivingFailure),
      ("자전거 요청 경로, 좌표와 단위", Checks.checkBicycleResponse),
      ("도보 응답 좌표, 구간 안내와 단위", Checks.checkResponse),
      ("조회 실패와 유효하지 않은 경로", Checks.checkInvalid),
      ("경로 재사용, 지도 조작, 실시간 추적과 종료", Checks.checkGuidance),
      ("상세 뒤로 가기 시 추천 페이지와 목록 상태 복원", Checks.checkResults),
      ("추천 실패 시 장소 표시, 정상 추천과 빈 결과", Checks.checkRecommendationFallback),
      ("실제 0건과 도보 조회 실패·미확인 안내", Checks.checkWalkingSearchOutcomes),
      ("분 단위 검색과 구형 시간 코드 전송", Checks.checkSearchMinuteRequests),
      ("예산과 취향, 포함·제외 ID 전송", Checks.checkSearchPreferenceRequests),
      ("혼합 시간과 잘못된 분·선호 전송 차단", Checks.checkInvalidActivityRequests),
      ("신규 추천 응답과 대체·미확인 상태", Checks.checkActivityNetworkResults),
      ("추천 10곳 순위와 다음 요청의 마감 유지", Checks.checkActivityNetworkOrder),
      ("신규 추천 HTTP 오류와 응답 검증", Checks.checkActivityNetworkFailures),
      ("전송 중인 추천 요청 취소", Checks.checkActivityNetworkCancellation),
      ("지도 추천 제출과 저장 장소 범위", Checks.checkActivitySubmission),
      ("추천 재시도와 동의 철회", Checks.checkActivityRetry),
      ("추천 상세의 일정과 전체 후보", Checks.checkActivityDetail),
      ("조건 기준 추천과 입장 마감", Checks.checkFallbackDetail),
      ("추천 상세 샘플 10종과 목록 근거", Checks.checkDetailCases),
      ("상세 설명의 선택·동의·비교 제한", Checks.checkDetailRestrictions),
      ("상세 주소와 원본 요약·숨김·동의 전송", Checks.checkDetailNetwork),
      ("상세 요청 차단과 HTTP 오류 구분", Checks.checkDetailFailures),
      ("상세 통신 취소", Checks.checkDetailCancellation),
      ("검색 내 설명 재사용과 새 검색 초기화", Checks.checkDetailReuse),
      ("상세 실패 및 잘못된 시간 합계 재시도", Checks.checkDetailRetry),
      ("비교 만료·숨김과 동의 철회", Checks.checkDetailVisibility),
      ("두 호출의 동일 상세 응답 공유", Checks.checkSharedDetailSuccess),
      ("마지막 상세 요청 취소와 재시도", Checks.checkLastDetailCancellation),
      ("상세 요청 공유와 개별 취소", Checks.checkDetailSharing),
      ("검색 교체·동의 철회 후 늦은 상세 무시", Checks.checkLateDetail),
      ("상세 생성 중 선택 만료", Checks.checkDetailExpiryInFlight),
      ("검색 요약 전달과 이전 목록 호환", Checks.checkDetailContext),
      ("공통 추천 응답 10종과 고정 시각", Checks.checkRecommendationCases),
      ("신규 추천 필수값과 시간 합계", Checks.checkRecommendationValidation),
      ("이전 즐겨찾기와 조건 기준 추천 복원", Checks.checkRecommendationStorage),
      ("상세 뒤로 가기 시 키워드 조건과 접힌 목록 복원", Checks.checkKeywordReturn),
      ("지도만 보기에서 안내 종료 후 초기 화면 표시", Checks.checkMapReturn),
      ("키워드 결과 마커에서 안내 종료 후 열린 목록 초기화", Checks.checkKeywordMarker),
      ("추천 마커에서 안내 종료 후 추천 페이지 초기화", Checks.checkRecommendationMarker),
      ("가까운 곳 마커에서 안내 종료 후 검색 기준 초기화", Checks.checkNearbyMarker),
      ("경로 조회 중 종료 후 열린 목록과 선택 마커 초기화", Checks.checkLoadingReturn),
      ("재시도 중 종료 후 접힌 목록 초기화와 지연 오류 무시", Checks.checkRetryReturn),
      ("같은 좌표 재시도와 중복 재시도 방지", Checks.checkRetry),
      ("안내 종료 후 이전 검색 무시와 새 검색 실행", Checks.checkPendingSearchReset),
      ("조회 중 종료와 지연 응답", Checks.checkEnd),
      ("연속 조회 시 이전 응답 무시", Checks.checkReplacement)
    ]

    for (name, run) in cases {
      /// 개별 검사의 시작 시각이다.
      let began = ContinuousClock.now
      do {
        try await run()
        print("✅ \(name) (\(self.elapsed(began)))")
      } catch {
        failed += 1
        print("❌ \(name) (\(self.elapsed(began))) — \(error)")
      }
    }

    print("전체 \(cases.count) | 성공 \(cases.count - failed) | 실패 \(failed)")
    print("검사 시간 \(self.elapsed(start))")
    if failed > 0 { exit(1) }
  }
}
