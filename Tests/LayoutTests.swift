// SPDX-License-Identifier: GPL-3.0
import AppKit

// Run the production constraints in the Mac CI job. The test supplies the
// position of the guides because UIKit and Gecko require an iOS device.
private final class Canvas: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
func testChatLayout() {
    for constrainPhoneWidth in [true, false] {
        for device in [ChatDevice.phone, .tablet] {
            let canvas = Canvas(frame: NSRect(x: 0, y: 0, width: 375, height: 812))
            let root = Canvas(frame: canvas.frame)
            canvas.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(canvas)
            let windowWidth = canvas.widthAnchor.constraint(equalToConstant: 375)
            let windowHeight = canvas.heightAnchor.constraint(equalToConstant: 812)
            let page = NSView()
            let bar = NSView()
            let safe = NSLayoutGuide()
            let keyboard = NSLayoutGuide()
            for child in [page, bar] {
                child.translatesAutoresizingMaskIntoConstraints = false
                canvas.addSubview(child)
            }
            canvas.addLayoutGuide(safe)
            canvas.addLayoutGuide(keyboard)
            let left = safe.leftAnchor.constraint(equalTo: canvas.leftAnchor)
            let right = safe.rightAnchor.constraint(equalTo: canvas.rightAnchor)
            let top = keyboard.topAnchor.constraint(equalTo: canvas.bottomAnchor)
            NSLayoutConstraint.activate([
                canvas.leftAnchor.constraint(equalTo: root.leftAnchor),
                canvas.topAnchor.constraint(equalTo: root.topAnchor),
                windowWidth, windowHeight,
                left, right, top,
                safe.topAnchor.constraint(equalTo: canvas.topAnchor, constant: 24),
                safe.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -20),
                keyboard.leftAnchor.constraint(equalTo: canvas.leftAnchor),
                keyboard.rightAnchor.constraint(equalTo: canvas.rightAnchor),
                keyboard.bottomAnchor.constraint(equalTo: canvas.bottomAnchor),
                bar.heightAnchor.constraint(equalToConstant: 46)
            ])
            device.constrain(
                page,
                inside: safe,
                header: bar,
                keyboard: keyboard,
                constrainPhoneWidth: constrainPhoneWidth
            )
            let phoneLandscapeExpected: CGFloat = constrainPhoneWidth ? 599 : 712
            let sizes: [(CGFloat, CGFloat, CGFloat, CGFloat, Bool)] = device == .phone
                ? [(375, 812, 0, 375, false), (812, 375, 50, phoneLandscapeExpected, false), (375, 812, 0, 375, false)]
                : [(744, 1133, 0, 744, false), (1133, 744, 0, 838, true), (1024, 768, 0, 758, true), (375, 744, 0, 375, false), (744, 1133, 0, 744, false)]
            for (width, height, inset, expected, wide) in sizes {
                root.setFrameSize(NSSize(width: width, height: height))
                windowWidth.constant = width
                windowHeight.constant = height
                let pinned = device.canPin(width: width - 2 * inset)
                let rail: CGFloat = pinned ? device.sidebarWidth(width) : 0
                precondition(pinned == wide)
                left.constant = inset + rail
                right.constant = -inset
                precondition(device.sidebarWidth(width) < width)
                for overlap: CGFloat in [20, 220, 260, 44, 20] {
                    top.constant = -overlap
                    root.layoutSubtreeIfNeeded()
                    let frame = page.frame
                    precondition(canvas.frame.size == NSSize(width: width, height: height))
                    precondition(frame.minX >= inset && frame.maxX <= width - inset)
                    precondition(!page.hasAmbiguousLayout)
                    precondition(abs(frame.width - expected) < 1 && abs(frame.midX - (width + rail) / 2) < 1,
                                 "Unexpected page width or center \(frame) at \(width)")
                    precondition(bar.frame.minY == 24 && frame.minY == 70 && frame.maxY == height - max(20, overlap),
                                 "Unexpected keyboard layout \(frame) at \(height), overlap \(overlap)")
                }
            }
        }
    }
    print("PASS: 80 Auto Layout cases for phone/tablet, chat narrow vs full-width web apps, pinned/overlay sidebars and keyboard changes")
}
