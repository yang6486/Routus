import UIKit

/// 검색 결과 시트에서 장소와 추천 활동을 표시하는 행이다.
final class PlaceResultCell: UITableViewCell {
  /// 추천 상세와 같은 서울 시각 표기 형식이다.
  private static let clock: DateFormatter = {
    /// 기기 시간대와 관계없이 서울 시각을 표시한다.
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ko_KR")
    formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
    formatter.dateFormat = "HH:mm"
    return formatter
  }()

  /// 셀 재사용 식별자.
  static let reuseIdentifier = "PlaceResultCell"

  /// 추천 행의 배경이다.
  @IBOutlet private weak var cardView: UIView!
  /// 지도에서 선택된 장소를 표시하는 배경.
  @IBOutlet private weak var selectionHighlightView: UIView!
  /// 장소 사진을 표시하는 이미지 뷰.
  @IBOutlet private weak var iconImageView: UIImageView!
  /// 장소 이름.
  @IBOutlet private weak var nameLabel: UILabel!
  /// 카테고리와 직선거리.
  @IBOutlet private weak var metaLabel: UILabel!
  /// 장소 주소.
  @IBOutlet private weak var addressLabel: UILabel!

  /// 현재 목록 순번과 대표 또는 대안 구분이다.
  @IBOutlet private weak var rankLabel: UILabel!
  /// 추천 결과에 연결된 활동 이름을 표시한다.
  @IBOutlet private weak var activityLabel: UILabel!
  /// 추천 시간과 비용을 모아 표시하는 영역이다.
  @IBOutlet private weak var metricsStack: UIStackView!
  /// 편도 도보와 현장 시간 및 총 소요 시간을 표시한다.
  @IBOutlet private weak var recommendationDetailsLabel: UILabel!
  /// 서울 기준 종료 예정 시각과 마감까지의 여유를 표시한다.
  @IBOutlet private weak var endLabel: UILabel!
  /// 필수 비용과 남은 예산을 원 단위로 표시한다.
  @IBOutlet private weak var priceLabel: UILabel!
  /// 영업 일정을 확인하지 못한 경우 안내한다.
  @IBOutlet private weak var hoursLabel: UILabel!
  /// 현재 탐색에서 추천 장소를 숨기는 버튼이다.
  @IBOutlet private weak var hidePlaceButton: UIButton!
  /// 결과 행의 장소를 즐겨찾기에 추가하거나 취소한다.
  @IBOutlet private weak var favoriteButton: UIButton!

  /// 현재 장소에 대한 관심 없음 선택을 시트에 전달한다.
  private var onHidePlace: (() -> Void)?
  /// 현재 셀의 장소를 저장하거나 취소하는 동작이다.
  private var onFavorite: (() -> Void)?
  /// 재사용 전에 취소할 장소 사진 조회 작업이다.
  private var photoTask: Task<Void, Never>?

  /// 재사용 전에 이전 장소의 하트 동작과 사진 조회를 해제한다.
  override func prepareForReuse() {
    super.prepareForReuse()
    self.onFavorite = nil
    self.onHidePlace = nil
    self.photoTask?.cancel()
    self.iconImageView.image = nil
    self.accessibilityCustomActions = nil
  }

  // MARK: - 결과 표시

  /// 장소 정보와 선택 상태를 행에 표시한다.
  ///
  /// - Parameters:
  ///   - place: 표시할 장소.
  ///   - number: 추천 목록에 표시할 1부터 시작하는 순번이며 일반 검색이면 nil이다.
  ///   - context: 현재 추천 묶음의 예산과 일정 판정 정보다.
  ///   - isSelected: 지도에서 선택된 장소인지 여부.
  ///   - isSaved: 즐겨찾기에 저장됐는지 여부.
  ///   - onHidePlace: 관심 없음을 눌렀을 때 실행할 동작이다.
  ///   - onFavorite: 결과 행의 즐겨찾기 버튼을 눌렀을 때 실행할 동작.
  func configure(
    with place: Place,
    number: Int? = nil,
    context: RecommendationDetailViewModel.Context? = nil,
    isSelected: Bool,
    isSaved: Bool,
    onHidePlace: (() -> Void)? = nil,
    onFavorite: (() -> Void)?
  ) {
    self.onHidePlace = onHidePlace
    self.hidePlaceButton.isHidden = onHidePlace == nil
    self.onFavorite = onFavorite
    /// 활동이 포함된 추천 행에만 표시할 정보다.
    let activity = number == nil ? nil : place.recommendation
    self.cardView.isHidden = activity == nil
    self.rankLabel.isHidden = activity == nil
    self.activityLabel.isHidden = activity == nil
    self.metricsStack.isHidden = activity == nil
    if let activity, let number {
      self.rankLabel.text = number == 1 ? "1 · 대표 추천" : "\(number) · 대안"
      self.activityLabel.text = activity.activityName
      self.configureMetrics(for: place, activity: activity, context: context)
    }

    self.favoriteButton.isHidden = onFavorite == nil
    self.showFavorite(isSaved: isSaved)
    self.nameLabel.text = place.name
    self.loadPhoto(for: place)

    /// 검색 기준점에서의 직선거리와 카테고리를 담는다.
    var meta = [place.category]
    if let distance = place.distanceMeters {
      meta.append("직선 \(PlaceFormatters.distanceText(meters: distance))")
    }
    self.metaLabel.text = meta.joined(separator: " · ")
    self.addressLabel.text = place.details?.address
    self.addressLabel.isHidden = place.details?.address == nil
    self.setMarkerSelected(isSelected)

    /// VoiceOver에서 읽어 줄 장소와 활동 정보다.
    var labels: [UILabel] = [self.nameLabel, self.metaLabel, self.addressLabel]
    if activity != nil {
      labels.insert(contentsOf: [self.rankLabel, self.activityLabel], at: 0)
      labels += [self.recommendationDetailsLabel, self.endLabel, self.priceLabel, self.hoursLabel]
    }
    self.accessibilityLabel = labels
      .filter { !$0.isHidden }
      .compactMap(\.text)
      .joined(separator: ", ")
    self.accessibilityHint = activity == nil ? "장소 상세를 엽니다" : "추천 상세를 엽니다"
    self.isAccessibilityElement = true
  }

  /// 추천 상세와 같은 일정 판정으로 종료 시각과 여유를 표시한다.
  ///
  /// - Parameters:
  ///   - place: 추천 장소다.
  ///   - activity: 시간과 1인 비용을 담은 활동이다.
  ///   - context: 검색 당시의 예산과 일정 판정 정보다.
  private func configureMetrics(
    for place: Place,
    activity: Recommendation,
    context: RecommendationDetailViewModel.Context?
  ) {
    /// 추천에 등록된 필수 비용이며 이전 응답에서는 장소 가격을 사용한다.
    let price = activity.estimatedCostKRWPerPerson
      ?? (activity.activityID == nil ? place.details?.priceKRWPerPerson : nil)
    self.priceLabel.text = self.priceText(price, budget: context?.budget)
    self.hoursLabel.isHidden = activity.hoursVerified != false

    /// 현장 시간만 제공하는 이전 응답에서도 확인된 시간을 표시한다.
    var durations = [String]()
    if let walk = activity.walkingDurationSeconds {
      durations.append("도보 \(Int(ceil(Double(walk) / 60)))분")
    }
    if let stay = activity.estimatedDurationSeconds {
      durations.append("현장 \(Int(ceil(Double(stay) / 60)))분")
    }
    if let total = activity.totalDurationSeconds {
      durations.append("총 \(Int(ceil(Double(total) / 60)))분")
    }
    self.recommendationDetailsLabel.text = durations.joined(separator: " · ")
    self.recommendationDetailsLabel.isHidden = durations.isEmpty
    self.endLabel.isHidden = context == nil
    guard let context else { return }
    guard let schedule = context.schedule(place, Date()) else {
      self.endLabel.isHidden = true
      return
    }

    /// 종료 시각에서 마감까지 남은 온전한 분이다.
    let remaining = Int(schedule.deadline.timeIntervalSince(schedule.endAt) / 60)
    /// 서울 기준 종료 예정 시각이다.
    let end = Self.clock.string(from: schedule.endAt)
    self.endLabel.text = "\(end) 종료 예정 · 여유 \(remaining)분"
  }

  /// 무료와 가격 미확인을 구분하고 예산이 지정된 경우 잔액을 표시한다.
  ///
  /// - Parameters:
  ///   - price: 1인 필수 비용이며 단위는 원이다.
  ///   - budget: 검색에 적용한 1인 예산 상한이며 단위는 원이다.
  /// - Returns: 추천 카드에 표시할 비용과 예산 문구다.
  private func priceText(_ price: Int?, budget: Int?) -> String {
    guard let price, price >= 0 else { return "가격 미확인" }
    /// 필수 비용이 없는 활동은 무료로 표시한다.
    let cost = price == 0 ? "무료" : "1인 \(price.formatted())원"
    guard let budget else { return cost }
    return "\(cost) · 남은 예산 \((budget - price).formatted())원"
  }

  /// 즐겨찾기 버튼의 아이콘과 화면 읽기용 이름을 갱신한다.
  ///
  /// - Parameter isSaved: 현재 장소가 즐겨찾기에 저장됐는지 여부.
  func showFavorite(isSaved: Bool) {
    /// 빨간색으로 표시할 현재 저장 상태의 하트 이미지다.
    let image = UIImage(systemName: isSaved ? "heart.fill" : "heart")?
      .withTintColor(.systemRed, renderingMode: .alwaysOriginal)
    self.favoriteButton.setImage(image, for: .normal)
    self.favoriteButton.accessibilityLabel = isSaved ? "즐겨찾기 취소" : "즐겨찾기에 추가"
    self.accessibilityCustomActions = self.onFavorite.map { _ in
      /// 셀 항목과 같은 곳에서 실행할 수 있는 VoiceOver 저장 동작이다.
      let action = UIAccessibilityCustomAction(
        name: self.favoriteButton.accessibilityLabel ?? "즐겨찾기",
        actionHandler: { [weak self] _ in
          self?.onFavorite?()
          return true
        }
      )
      guard let hide = self.onHidePlace else { return [action] }
      /// 화면 읽기 사용자도 동일한 장소를 숨길 수 있다.
      let dismiss = UIAccessibilityCustomAction(name: "관심 없음") { _ in
        hide()
        return true
      }
      return [action, dismiss]
    }
  }

  /// 표시 중인 장소를 이번 탐색에서 숨긴다.
  ///
  /// - Parameter sender: 선택한 카드의 관심 없음 버튼이다.
  @IBAction private func hidePlaceDidTap(_ sender: UIButton) {
    self.onHidePlace?()
  }

  /// 결과 행의 저장 또는 취소를 요청한다.
  ///
  /// - Parameter sender: 사용자가 누른 즐겨찾기 버튼.
  @IBAction private func favoriteDidTap(_ sender: UIButton) {
    self.onFavorite?()
  }

  /// 지도에서 선택된 마커와 같은 장소임을 행 배경으로 구분한다.
  ///
  /// - Parameter isSelected: 지도에서 현재 선택된 장소인지 나타낸다.
  func setMarkerSelected(_ isSelected: Bool) {
    self.selectionHighlightView.isHidden = !isSelected
    self.accessibilityTraits = isSelected ? [.button, .selected] : .button
  }

  /// 사진을 받기 전 카테고리별 임시 사진을 표시한다.
  ///
  /// - Parameter place: 행에 표시할 장소다.
  private func loadPhoto(for place: Place) {
    self.photoTask?.cancel()
    self.iconImageView.image = PlacePhoto.bundled(
      category: place.category,
      url: place.details?.imageURL
    )
    guard let url = place.details?.imageURL else { return }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.iconImageView.image = image
    }
  }
}
