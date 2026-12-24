// SPDX-License-Identifier: MIT

import AppKit
import TabtopUI

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
