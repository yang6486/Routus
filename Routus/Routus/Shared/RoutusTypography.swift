import UIKit

/// 앱 화면에 사용하는 프리텐다드 글꼴과 텍스트 스타일을 관리한다.
enum RoutusTypography {
  /// 앱에 포함된 프리텐다드 글꼴의 굵기다.
  enum Weight: String {
    /// 본문, 안내 문구, 상세 주소에 사용하는 기본 굵기다.
    case regular = "Regular"
    /// 탭과 보조 동작에 사용하는 중간 굵기다.
    case medium = "Medium"
    /// 작은 제목과 버튼에 사용하는 굵기다.
    case semibold = "SemiBold"
    /// 화면과 콘텐츠의 주요 제목에 사용하는 굵기다.
    case bold = "Bold"

    /// 글꼴 리소스를 사용할 수 없을 때 적용하는 시스템 글꼴 굵기다.
    var systemWeight: UIFont.Weight {
      switch self {
      case .regular: return .regular
      case .medium: return .medium
      case .semibold: return .semibold
      case .bold: return .bold
      }
    }
  }

  /// 기존 Storyboard 글꼴의 크기와 텍스트 스타일을 프리텐다드로 옮긴다.
  ///
  /// - Parameters:
  ///   - original: Storyboard 또는 UIKit이 지정한 글꼴이다.
  ///   - scales: 고정 크기에도 시스템 글자 크기 설정을 적용할지 여부다.
  ///   - traits: 현재 화면의 글자 크기 설정을 포함한 특성이다.
  /// - Returns: 화면에 적용할 글꼴이다.
  static func matching(
    _ original: UIFont,
    scales: Bool,
    compatibleWith traits: UITraitCollection
  ) -> UIFont {
    guard original.familyName != "Pretendard" else { return original }
    if let style = original.fontDescriptor.object(forKey: .textStyle) as? String {
      return self.preferred(UIFont.TextStyle(rawValue: style), compatibleWith: traits)
    }

    /// Storyboard나 UIKit이 지정한 글꼴의 특성이다.
    let fontTraits = original.fontDescriptor.object(
      forKey: .traits
    ) as? [UIFontDescriptor.TraitKey: Any]
    /// 기존 글꼴 굵기다.
    let weight = fontTraits?[.weight] as? CGFloat ?? UIFont.Weight.regular.rawValue
    /// 기존 고정 크기와 굵기에 대응하는 글꼴이다.
    let font = self.font(size: original.pointSize, weight: self.designWeight(for: weight))
    return scales ? UIFontMetrics.default.scaledFont(for: font, compatibleWith: traits) : font
  }

  /// 텍스트 스타일에 맞는 크기와 굵기로 프리텐다드 글꼴을 만들고 글자 크기 설정을 적용한다.
  ///
  /// - Parameters:
  ///   - style: 글자 크기를 조절할 때 사용할 UIKit 텍스트 스타일이다.
  ///   - size: 기본 글자 크기(포인트)다. nil이면 스타일의 기본 크기를 쓴다.
  ///   - weight: 직접 지정할 굵기다. nil이면 스타일에 맞는 굵기를 쓴다.
  ///   - traits: 화면 특성이다. nil이면 UIKit의 현재 설정을 쓴다.
  /// - Returns: 글자 크기 설정이 반영된 글꼴이다.
  static func preferred(
    _ style: UIFont.TextStyle,
    size: CGFloat? = nil,
    weight: Weight? = nil,
    compatibleWith traits: UITraitCollection? = nil
  ) -> UIFont {
    /// 기본 글자 크기를 조회하는 기준 특성이다.
    let standardTraits = UITraitCollection(preferredContentSizeCategory: .large)
    /// 크기 조절 전의 글자 크기(포인트)다.
    let baseSize = size ?? UIFont.preferredFont(
      forTextStyle: style,
      compatibleWith: standardTraits
    ).pointSize
    /// 시스템 글자 크기 설정을 반영하기 전의 프리텐다드 글꼴이다.
    let font = self.font(size: baseSize, weight: weight ?? self.designWeight(for: style))
    return UIFontMetrics(forTextStyle: style).scaledFont(for: font, compatibleWith: traits)
  }

  /// 탭 제목처럼 고정 크기가 필요한 곳에 프리텐다드 글꼴을 만든다.
  ///
  /// - Parameters:
  ///   - size: 글자 크기(포인트)다.
  ///   - weight: 화면에서 사용할 글꼴 굵기다.
  /// - Returns: 지정한 크기와 굵기의 글꼴이다.
  static func font(size: CGFloat, weight: Weight) -> UIFont {
    return UIFont(name: "Pretendard-\(weight.rawValue)", size: size)
      ?? UIFont.systemFont(ofSize: size, weight: weight.systemWeight)
  }

  /// 시안의 제목과 본문 위계에 맞는 굵기를 고른다.
  ///
  /// - Parameter style: Storyboard 또는 UIKit 텍스트 스타일이다.
  /// - Returns: 스타일에 대응하는 프리텐다드 글꼴 굵기다.
  private static func designWeight(for style: UIFont.TextStyle) -> Weight {
    switch style {
    case .largeTitle, .title1, .title2: return .bold
    case .title3, .headline: return .semibold
    default: return .regular
    }
  }

  /// Storyboard에서 지정한 고정 글꼴 굵기에 가장 가까운 앱 글꼴을 고른다.
  ///
  /// - Parameter systemWeight: UIKit 글꼴의 굵기 값이다.
  /// - Returns: 지정한 값에 대응하는 프리텐다드 글꼴 굵기다.
  private static func designWeight(for systemWeight: CGFloat) -> Weight {
    switch systemWeight {
    case UIFont.Weight.bold.rawValue...: return .bold
    case UIFont.Weight.semibold.rawValue...: return .semibold
    case UIFont.Weight.medium.rawValue...: return .medium
    default: return .regular
    }
  }
}

/// Storyboard의 텍스트 스타일을 프리텐다드로 표시하는 레이블이다.
final class RoutusLabel: UILabel {
  /// 레이블을 로드하면 크기와 글자 크기 조절 설정을 글꼴에 반영한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.font = RoutusTypography.matching(
      self.font,
      scales: self.adjustsFontForContentSizeCategory,
      compatibleWith: self.traitCollection
    )
  }
}

/// Storyboard와 UIKit 설정으로 표시하는 버튼 제목에 프리텐다드를 적용한다.
final class RoutusButton: UIButton {
  /// Storyboard의 기본 제목 글꼴을 적용하고 버튼 설정 갱신을 요청한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    if self.configuration == nil, let label = self.titleLabel {
      label.font = RoutusTypography.matching(
        label.font,
        scales: label.adjustsFontForContentSizeCategory,
        compatibleWith: self.traitCollection
      )
    }

    self.setNeedsUpdateConfiguration()
    self.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
      (button: RoutusButton, _: UITraitCollection) in
      button.setNeedsUpdateConfiguration()
    }
  }

  /// 버튼 설정이 새로 만들어진 경우 제목과 부제의 글꼴 변환을 연결한다.
  override func updateConfiguration() {
    super.updateConfiguration()
    guard var configuration = self.configuration,
      configuration.titleTextAttributesTransformer == nil else { return }

    configuration.titleTextAttributesTransformer = self.fontTransformer(style: .headline)
    configuration.subtitleTextAttributesTransformer = self.fontTransformer(style: .footnote)
    self.configuration = configuration
  }

  /// 원래 버튼 속성을 유지하면서 글꼴만 교체하는 변환을 만든다.
  ///
  /// - Parameter style: 원래 글꼴이 지정되지 않았을 때 사용할 텍스트 스타일이다.
  /// - Returns: 버튼 글자 속성에 적용할 변환이다.
  private func fontTransformer(
    style: UIFont.TextStyle
  ) -> UIConfigurationTextAttributesTransformer {
    return UIConfigurationTextAttributesTransformer { [weak self] attributes in
      guard let self else { return attributes }
      /// 버튼 색과 기타 속성을 유지할 작업 값이다.
      var result = attributes
      if let original = attributes.font {
        result.font = RoutusTypography.matching(
          original,
          scales: false,
          compatibleWith: self.traitCollection
        )
      } else {
        result.font = RoutusTypography.preferred(style, compatibleWith: self.traitCollection)
      }
      return result
    }
  }
}

/// Storyboard의 일반 입력창에 프리텐다드를 적용한다.
final class RoutusTextField: UITextField {
  /// 입력창을 로드하면 Storyboard의 텍스트 스타일을 글꼴에 반영한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    guard let font = self.font else { return }
    self.font = RoutusTypography.matching(
      font,
      scales: self.adjustsFontForContentSizeCategory,
      compatibleWith: self.traitCollection
    )
  }
}

/// 검색창의 입력값과 안내 문구에 프리텐다드를 적용한다.
final class RoutusSearchBar: UISearchBar {
  /// 앱의 본문 스타일을 검색 입력창에 적용한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.searchTextField.font = RoutusTypography.preferred(
      .body,
      compatibleWith: self.traitCollection
    )
    self.searchTextField.adjustsFontForContentSizeCategory = true
  }
}
