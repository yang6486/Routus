import Foundation

/// 경로 진행률과 장소 상세 표시를 검증한다.
extension Checks {
  /// 모의 경로의 출발지다.
  static let start = Coordinate(latitude: 37, longitude: 127)
  /// 모의 경로의 도착지다.
  static let end = Coordinate(latitude: 37.002, longitude: 127)
  /// 중복 좌표가 포함된 직선 경로다.
  static let route = WalkingRoute(
    coordinates: [start, start, end],
    distanceMeters: 240,
    expectedTravelTimeSeconds: 180
  )

  /// 수평 오차 경계와 경로 이탈 시 진행률을 확인한다.
  ///
  /// - Throws: 부정확한 위치가 반영되거나 복귀하지 못하면 실패한다.
  static func checkAccuracy() throws {
    /// 측정값에 따라 바뀌는 진행 상태다.
    var progress = WalkingRouteProgress(route: self.route, destination: self.end)
    for accuracy in [-1.0, 30.1] {
      progress.update(at: self.end, accuracy: accuracy, date: Date())
      try check(progress.remainingMeters == 240, "오차 \(accuracy)m인 위치 반영")
    }
    /// 경로에서 동쪽으로 벗어난 좌표다.
    let outside = Coordinate(latitude: 37.001, longitude: 127.002)
    progress.update(at: outside, accuracy: 5, date: Date())
    try check(progress.isOffRoute && progress.remainingMeters == 240, "이탈 중 진행률 변경")
    /// 경로에 다시 진입한 중간 좌표다.
    let mid = Coordinate(latitude: 37.001, longitude: 127)
    progress.update(at: mid, accuracy: 30, date: Date())
    try check(!progress.isOffRoute && progress.remainingSeconds == 90, "복귀 후 시간 오류")
  }

  /// 긴 측정 공백 후 도착 확인 시간을 다시 계산하는지 확인한다.
  ///
  /// - Throws: 도착 판정이나 잔여 거리가 다르면 실패한다.
  static func checkArrival() throws {
    /// 도착 판정을 위한 진행 상태다.
    var progress = WalkingRouteProgress(route: self.route, destination: self.end)
    for seconds in [0.0, 16, 17, 18] {
      /// 첫 측정 기준 경과 시간으로 만든 시각이다.
      let date = Date(timeIntervalSince1970: seconds)
      progress.update(at: self.end, accuracy: 20, date: date)
      try check(progress.hasArrived == (seconds == 18), "\(seconds)초 도착 판정 오류")
    }
    progress.update(at: self.start, accuracy: 5, date: Date())
    try check(progress.remainingMeters == 0 && progress.upcoming.isEmpty, "도착 후 안내 재개")
  }

  /// 빈 상세 데이터와 근사 좌표를 가진 장소다.
  static let place = PlaceDetail(
    id: "A",
    name: "도착",
    category: "공원",
    purpose: nil,
    details: nil,
    latitude: 37,
    longitude: 127,
    isApproximateLocation: true
  )

  /// 누락된 정보와 부정확한 목적지를 구분한다.
  ///
  /// - Throws: 대체 문구나 좌표 처리가 다르면 실패한다.
  static func checkMissing() throws {
    /// 정보가 누락된 상세 화면 상태다.
    let model = PlaceDetailViewModel(place: self.place)
    try check(model.displayText(" \n ") == "정보 없음", "공백 처리")
    try check(model.ratingText == "정보 없음", "평점 누락")
    try check(model.ratingSummary == "평점 정보 없음", "평점 대체 문구")
    try check(model.address == nil, "없는 주소의 복사 허용")
    try check(model.priceText == "1인 가격 · 정보 없음", "가격 누락")
    try check(model.distanceText == nil, "거리 누락")
    try check(model.destinationCoordinate == nil, "행정 구역 중심을 목적지로 사용")
  }

  /// 복사 가능한 주소와 직선거리 단위, 무료·유료 가격, 목적지 전달을 확인한다.
  ///
  /// - Throws: 표시 형식이나 목적지 정보가 바뀌면 실패한다.
  static func checkDetails() throws {
    for price in [0, 8500] {
      /// 가격과 평점을 포함하는 가상 장소다.
      let detail = PlaceDetail(
        id: "B",
        name: "전시관",
        category: "문화",
        purpose: nil,
        details: .init(
          address: price == 0 ? " 정보 없음 " : "  서울 성동구 성수이로 88\n",
          summary: nil,
          imageURL: nil,
          rating: 4.7,
          reviewCount: 132,
          openingHoursText: nil,
          priceKRWPerPerson: price
        )
      )
      /// 거리 경계를 비교할 화면 상태다.
      var model = PlaceDetailViewModel(place: detail, distanceMeters: 999)
      try check(model.address == (price == 0 ? nil : "서울 성동구 성수이로 88"), "복사할 주소")
      try check(model.ratingSummary == model.ratingText, "평점 요약")
      try check(model.ratingText == "4.7 (리뷰 132개)", "평점과 리뷰")
      try check(model.priceText == (price == 0 ? "1인 무료" : "1인 8,500원"), "가격 표시")
      try check(model.distanceText == "직선거리 999m", "미터 표시")
      model.distanceMeters = 1000
      try check(model.distanceText == "직선거리 1km", "킬로미터 전환")
      /// 상세에서 전달한 목적지다.
      let target = model.destination(at: self.end)
      try check(target.id == detail.id && target.coordinate == self.end, "목적지 불일치")
    }
  }
}
