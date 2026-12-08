//! Native macOS floating permission guide for Silas.
//!
//! Opens System Settings > Privacy & Security > Accessibility with cold-launch retry and
//! shows a non-activating floating panel beside System Settings holding a draggable `Silas.app`
//! row tile. Automatically hides behind Touch ID / password sheets and closes once trusted.

#[cfg(target_os = "macos")]
extern "C" {
    fn silas_permission_guide_show();
    fn silas_permission_guide_close();
}

/// Show the floating drag-into-Accessibility helper on macOS (no-op on other OSes).
pub fn show_accessibility_guide() {
    #[cfg(target_os = "macos")]
    // SAFETY: dispatches onto the AppKit main queue and validates bundle URL / AX state safely.
    unsafe {
        silas_permission_guide_show();
    }
}

/// Dismiss the floating helper if currently shown.
#[allow(dead_code)]
pub fn close_guide() {
    #[cfg(target_os = "macos")]
    // SAFETY: dispatches onto the AppKit main queue.
    unsafe {
        silas_permission_guide_close();
    }
}

/// Pure helpers shared for cross-platform verification of macOS Accessibility list names and drag support.
pub fn accessibility_list_name(major: u32, minor: u32) -> &'static str {
    if major > 27 || (major == 27 && minor >= 3) {
        "System & App Protection Override"
    } else if major >= 27 {
        "Device Control and Data Access"
    } else {
        "Accessibility"
    }
}

pub fn accessibility_drag_supported(major: u32, minor: u32) -> bool {
    !(major > 27 || (major == 27 && minor >= 3))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn macos_version_list_names_and_drag_support() {
        assert_eq!(accessibility_list_name(15, 4), "Accessibility");
        assert!(accessibility_drag_supported(15, 4));
        assert_eq!(accessibility_list_name(27, 1), "Device Control and Data Access");
        assert!(accessibility_drag_supported(27, 1));
        assert_eq!(accessibility_list_name(27, 3), "System & App Protection Override");
        assert!(!accessibility_drag_supported(27, 3));
    }
}
