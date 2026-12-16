import Cocoa

// Each row reserves the intrinsic width of its buttons. The field or spacer
// receives the remaining space, including when buttons are hidden or renamed.
func panelRow(_ root:NSView, centerY:CGFloat, _ views:[NSView], flex:NSView, inset:CGFloat=20) {
    let row=NSStackView(views:views)
    row.orientation = .horizontal
    row.alignment = .centerY
    row.distribution = .fill
    row.spacing=14
    row.detachesHiddenViews=true
    row.translatesAutoresizingMaskIntoConstraints=false
    root.addSubview(row)
    for view in views {
        let stretches = view === flex
        view.setContentHuggingPriority(stretches ? .init(1):.defaultHigh,for:.horizontal)
        view.setContentCompressionResistancePriority(stretches ? .init(1):.required,for:.horizontal)
        if let button=view as? NSButton,!(button is NSPopUpButton),button.isBordered {
            button.widthAnchor.constraint(greaterThanOrEqualToConstant:68).isActive=true
        }
    }
    NSLayoutConstraint.activate([
        row.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:inset),
        row.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-inset),
        row.bottomAnchor.constraint(equalTo:root.bottomAnchor,constant:-(centerY-16)),
        row.heightAnchor.constraint(equalToConstant:32)
    ])
}
