import AppKit

// Point d'entrée : app de barre des menus, sans icône dans le Dock.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
