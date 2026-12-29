#if canImport(SwiftUI)
import SwiftUI
import UIKit

/// A SwiftUI underline tab bar driven by a ``SlidePagerModel``.
@available(iOS 17, *)
struct SlidePagerNativeTabBar: View {
    let model: SlidePagerModel
    let pages: [SlidePagerPageItem]
    let height: CGFloat

    private var clampedProgress: CGFloat {
        let upper = CGFloat(max(pages.count - 1, 0))
        guard model.pageProgress.isFinite else { return 0 }
        return min(max(0, model.pageProgress), upper)
    }

    var body: some View {
        GeometryReader { proxy in
            let tabWidth = proxy.size.width / CGFloat(max(pages.count, 1))
            ZStack(alignment: .bottomLeading) {
                HStack(spacing: 0) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                        tab(page, index: index)
                            .frame(width: tabWidth, height: proxy.size.height)
                    }
                }
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(width: tabWidth, height: 2)
                    .offset(x: clampedProgress * tabWidth)
                    .accessibilityIdentifier("slidepager.indicator")
            }
        }
        .frame(height: height)
        .background(.background)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func tab(_ page: SlidePagerPageItem, index: Int) -> some View {
        let selected = Int(clampedProgress.rounded()) == index
        return Button {
            if model.activeID == page.id {
                model.scrollToTop()
            } else {
                model.select(page.id)
            }
        } label: {
            HStack(spacing: 4) {
                if let image = selected ? (page.item?.selectedImage ?? page.item?.image) : page.item?.image {
                    Image(uiImage: image)
                }
                tabTitle(for: page, selected: selected)
                if let badge = page.item?.badge, !badge.isEmpty {
                    Text(badge)
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .background(Capsule().fill(Color.red))
                        .foregroundStyle(.white)
                }
            }
            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("slidepager.tab.\(page.title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func tabTitle(for page: SlidePagerPageItem, selected: Bool) -> some View {
        if let attributed = page.item?.attributedTitle,
           let swiftUIAttributed = try? AttributedString(attributed, including: \.uiKit) {
            Text(swiftUIAttributed)
        } else {
            Text(page.title)
                .fontWeight(selected ? .semibold : .regular)
        }
    }
}
#endif
