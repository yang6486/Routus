import UIKit

/// 지역 선택 시트의 결과 한 줄.
final class RegionCell: UITableViewCell {
  /// 셀 재사용 식별자.
  static let reuseIdentifier = "RegionCell"

  /// 지역 이름.
  @IBOutlet private weak var nameLabel: UILabel!
  /// 시·구 같은 보조 설명.
  @IBOutlet private weak var subtitleLabel: UILabel!

  /// 스토리보드에서 셀을 불러온 뒤 배경과 선택 스타일을 설정한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = .clear
  }

  /// 지역 이름과 보조 설명을 행에 표시한다.
  ///
  /// - Parameter region: 표시할 지역.
  func configure(with region: SearchRegion) {
    self.nameLabel.text = region.name
    /// 시·구 정보가 공백뿐이면 보조 설명과 읽기 문구에서 제외한다.
    let subtitle = region.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    self.subtitleLabel.text = subtitle
    self.subtitleLabel.isHidden = subtitle.isEmpty
    self.isAccessibilityElement = true
    self.accessibilityLabel = [region.name, subtitle]
      .filter { !$0.isEmpty }
      .joined(separator: ", ")
    self.accessibilityHint = "이 지역을 검색 기준으로 선택합니다"
    self.accessibilityTraits = .button
  }
}
