import Foundation

/// Các cài đặt người dùng, lưu trong UserDefaults (SettingsView dùng cùng khóa qua @AppStorage).
enum Preferences {
    enum Key {
        static let hoverEnabled = "hoverEnabled"
        static let hoverOpenDelay = "hoverOpenDelay"      // giây
        static let hoverCloseDelay = "hoverCloseDelay"    // giây
        static let transientSeconds = "transientSeconds"  // giây
        static let clipboardEnabled = "clipboardEnabled"
        static let clipboardMaxItems = "clipboardMaxItems"
        static let otpPeekEnabled = "otpPeekEnabled"
        static let musicPeekEnabled = "musicPeekEnabled"
        static let lyricsEnabled = "lyricsEnabled"
        static let worldClockZones = "worldClockZones"        // chuỗi các identifier cách nhau bằng dấu phẩy
        static let pomodoroFocusMinutes = "pomodoroFocusMinutes"
        static let pomodoroShortMinutes = "pomodoroShortMinutes"
        static let pomodoroLongMinutes = "pomodoroLongMinutes"
        static let pomodoroCycles = "pomodoroCycles"
        static let pomodoroAutoStart = "pomodoroAutoStart"
        static let timerSoundEnabled = "timerSoundEnabled"
        static let calendarPeekEnabled = "calendarPeekEnabled"
        static let calendarPeekMinutes = "calendarPeekMinutes"
        static let lockEnabled = "lockEnabled"
        static let notificationsEnabled = "notificationsEnabled"
        static let notificationsClearSidebar = "notificationsClearSidebar"
        static let notificationsAvatars = "notificationsAvatars"
        static let hudEnabled = "hudEnabled"
        static let hudStyle = "hudStyle"                // "sides" (hai bên notch) | "below" (dãn xuống dưới notch như lúc sạc)
        static let islandGlass = "islandGlass"          // Liquid Glass của hệ thống ở nửa dưới của đảo khi mở rộng
        static let islandLens = "islandLens"            // kính bẻ cong tự dựng (Metal + ScreenCaptureKit), ưu tiên hơn islandGlass
        static let hudInterceptKeys = "hudInterceptKeys"
        static let lockMusicEnabled = "lockMusicEnabled"
        static let lockMusicY = "lockMusicY"
        static let lockCardBlur = "lockCardBlur"
        static let powerToastEnabled = "powerToastEnabled"
    }

    static func register() {
        UserDefaults.standard.register(defaults: [
            Key.hoverEnabled: true,
            Key.hoverOpenDelay: 0.12,
            Key.hoverCloseDelay: 0.12,
            Key.transientSeconds: 4.5,
            Key.clipboardEnabled: true,
            Key.clipboardMaxItems: 100,
            Key.otpPeekEnabled: true,
            Key.musicPeekEnabled: true,
            Key.lyricsEnabled: true,
            Key.worldClockZones: WorldClock.encode(WorldClock.defaultZones),
            Key.pomodoroFocusMinutes: 25,
            Key.pomodoroShortMinutes: 5,
            Key.pomodoroLongMinutes: 15,
            Key.pomodoroCycles: 4,
            Key.pomodoroAutoStart: true,
            Key.timerSoundEnabled: true,
            Key.calendarPeekEnabled: true,
            Key.calendarPeekMinutes: 10,
            Key.lockEnabled: true,
            Key.notificationsEnabled: true,
            Key.notificationsClearSidebar: true,
            Key.notificationsAvatars: true,
            Key.hudEnabled: true,
            Key.hudStyle: "sides",
            Key.islandGlass: false,
            Key.islandLens: false,
            Key.hudInterceptKeys: true,
            Key.lockMusicEnabled: true,
            Key.lockMusicY: 0.70,
            Key.lockCardBlur: 2.5,
            Key.powerToastEnabled: true,
        ])
    }
}
