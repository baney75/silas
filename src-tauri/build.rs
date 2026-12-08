fn main() {
    #[cfg(target_os = "macos")]
    {
        println!("cargo:rerun-if-changed=native/permission_guide.m");
        cc::Build::new()
            .file("native/permission_guide.m")
            .flag("-fobjc-arc")
            .compile("silas_permission_guide");
        for framework in ["AppKit", "ApplicationServices", "CoreGraphics", "QuartzCore"] {
            println!("cargo:rustc-link-lib=framework={framework}");
        }
    }
    tauri_build::build()
}
