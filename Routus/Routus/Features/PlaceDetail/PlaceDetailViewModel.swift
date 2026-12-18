import Foundation

/// 선택한 장소와 상세 화면에 표시할 문구를 관리합니다.
struct PlaceDetailViewModel {
  /// 상세 정보를 표시하고 지도 조회 결과를 반영할 장소입니다.
  var place: PlaceDetail
  /// 검색 기준점부터 장소까지의 직선거리이며 단위는 미터입니다.
  var distanceMeters: Int? = nil
  /// 장소 정보보다 우선할 미니 지도 중심의 위도와 경도이며 단위는 도입니다.
  var coordinate: (latitude: Double, longitude: Double)? = nil
  /// 이 장소가 즐겨찾기에 저장되어 있는지 나타냅니다.
  var isFavorite = false

  /// 확인할 수 없는 정보에 사용하는 대체 문구입니다.
  let missingText = "정보 없음"
  /// 숫자를 한국어 표기 방식으로 표시하기 위한 지역 설정입니다.
  private let locale = Locale(identifier: "ko_KR")

  /// 표시와 복사, 지도 검색에 함께 사용할 주소이며 대체 문구는 복사하지 않는다.
  var address: String? {
    /// 원본 주소 앞뒤의 줄바꿈과 공백만 제거한다.
    let address = self.place.details?.address?.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let address, !address.isEmpty, address != self.missingText else { return nil }
    return address
  }

  /// 별점이 없을 때 리뷰 수와 평점 누락을 구분한다.
  var ratingSummary: String {
    if self.place.details?.rating == nil && self.place.details?.reviewCount == nil {
      return "평점 \(self.missingText)"
    }
    return self.ratingText
  }

  /// 상세에 전달된 좌표를 우선하고 행정 구역 중심은 목적지에서 제외한다.
  var destinationCoordinate: Coordinate? {
    if let point = self.coordinate {
      return Coordinate(latitude: point.latitude, longitude: point.longitude)
    }
    guard self.place.isApproximateLocation != true,
      let latitude = self.place.latitude, let longitude = self.place.longitude else { return nil }
    return Coordinate(latitude: latitude, longitude: longitude)
  }

  /// 상세의 장소 정보와 주소로 확인한 좌표를 하나의 목적지로 묶는다.
  ///
  /// - Parameter coordinate: 장소 또는 상세 주소에서 얻은 좌표다.
  /// - Returns: 안내할 장소의 이름과 주소를 유지한 목적지다.
  func destination(at coordinate: Coordinate) -> Place {
    return Place(
      id: self.place.id,
      name: self.place.name,
      category: self.place.category,
      coordinate: coordinate,
      distanceMeters: self.distanceMeters,
      details: self.place.details,
      recommendation: nil
    )
  }

  /// 평점과 리뷰 수 중 제공된 항목을 조합한 문구입니다.
  var ratingText: String {
    /// 소수점 아래 한 자리까지 표시한 평점입니다.
    let rating = self.place.details?.rating?.formatted(
      .number.precision(.fractionLength(1)).locale(self.locale)
    )
    /// 천 단위 구분 기호를 적용한 리뷰 수입니다.
    let reviewCount = self.place.details?.reviewCount?.formatted(.number.locale(self.locale))

    /// 평점과 리뷰 수가 모두 있을 때 함께 표시할 값입니다.
    if let rating, let reviewCount {
      return "\(rating) (리뷰 \(reviewCount)개)"
    }
    /// 리뷰 수 없이 표시할 평점입니다.
    if let rating {
      return rating
    }
    /// 평점 없이 표시할 리뷰 수입니다.
    if let reviewCount {
      return "리뷰 \(reviewCount)개"
    }
    return self.missingText
  }

  /// 무료 여부와 정보 누락을 구분해 표시한 1인 가격입니다.
  var priceText: String {
    /// 장소에서 제공한 1인당 가격이며 단위는 원입니다.
    guard let price = self.place.details?.priceKRWPerPerson else {
      return "1인 가격 · \(self.missingText)"
    }
    if price == 0 {
      return "1인 무료"
    }
    return "1인 \(price.formatted(.number.locale(self.locale)))원"
  }

  /// 거리에 따라 미터 또는 킬로미터로 표시한 직선거리입니다.
  var distanceText: String? {
    /// 단위를 선택할 기준이 되는 미터 단위 직선거리입니다.
    guard let distance = self.distanceMeters else { return nil }

    if distance < 1_000 {
      return "직선거리 \(distance.formatted(.number.locale(self.locale)))m"
    }
    /// 소수점 아래 최대 한 자리까지 표시한 킬로미터 단위 거리입니다.
    let kilometers = (Double(distance) / 1_000).formatted(
      .number.precision(.fractionLength(0...1)).locale(self.locale)
    )
    return "직선거리 \(kilometers)km"
  }

  /// 비어 있거나 공백뿐인 상세 정보를 대체 문구로 바꿉니다.
  ///
  /// - Parameter text: 장소에서 제공한 원문입니다.
  /// - Returns: 표시할 내용이 있으면 원문을, 없으면 정보 없음 문구를 반환합니다.
  func displayText(_ text: String?) -> String {
    /// 공백 외의 문자가 포함된 원문입니다.
    guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return self.missingText
    }
    return text
  }
}
