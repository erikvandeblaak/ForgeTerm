//! Windows: gives forgeterm.exe its icon (Explorer, shortcuts, taskbar pins).
//! The .ico is rendered from assets/branding/forgeterm-logo.svg at build time
//! (PNG images in an ICO container, supported since Windows Vista) and embedded
//! with the Windows SDK resource compiler. Other targets: nothing to do.

use std::path::PathBuf;

const SIZES: [u32; 5] = [16, 24, 32, 48, 256];

fn main() {
    let logo = PathBuf::from("../../assets/branding/forgeterm-logo.svg");
    println!("cargo:rerun-if-changed={}", logo.display());
    println!("cargo:rerun-if-changed=build.rs");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows") {
        return;
    }
    let svg = std::fs::read(&logo).expect("read the logo");
    let tree = resvg::usvg::Tree::from_data(&svg, &resvg::usvg::Options::default())
        .expect("parse the logo");

    let mut images = Vec::new();
    for size in SIZES {
        let mut pixmap = resvg::tiny_skia::Pixmap::new(size, size).expect("pixmap");
        let scale = size as f32 / tree.size().width().max(tree.size().height());
        resvg::render(
            &tree,
            resvg::tiny_skia::Transform::from_scale(scale, scale),
            &mut pixmap.as_mut(),
        );
        images.push((size, pixmap.encode_png().expect("encode png")));
    }

    // ICONDIR + ICONDIRENTRY per image + the PNG data.
    let mut ico = Vec::new();
    ico.extend_from_slice(&[0, 0, 1, 0]);
    ico.extend_from_slice(&(images.len() as u16).to_le_bytes());
    let mut offset = 6 + 16 * images.len() as u32;
    for (size, png) in &images {
        let dim = if *size >= 256 { 0 } else { *size as u8 };
        ico.extend_from_slice(&[dim, dim, 0, 0]);
        ico.extend_from_slice(&1u16.to_le_bytes()); // colour planes
        ico.extend_from_slice(&32u16.to_le_bytes()); // bits per pixel
        ico.extend_from_slice(&(png.len() as u32).to_le_bytes());
        ico.extend_from_slice(&offset.to_le_bytes());
        offset += png.len() as u32;
    }
    for (_, png) in &images {
        ico.extend_from_slice(png);
    }

    let out = PathBuf::from(std::env::var("OUT_DIR").expect("OUT_DIR"));
    let ico_path = out.join("forgeterm.ico");
    std::fs::write(&ico_path, ico).expect("write icon");
    let rc_path = out.join("forgeterm.rc");
    // Resource id 1: Explorer uses the first icon resource of an executable.
    let mut rc = format!(
        "1 ICON \"{}\"\n",
        ico_path.display().to_string().replace('\\', "\\\\")
    );
    rc.push_str(&version_info());
    std::fs::write(&rc_path, rc).expect("write rc");
    embed_resource::compile(&rc_path, embed_resource::NONE)
        .manifest_optional()
        .expect("compile the icon resource (Windows SDK rc.exe)");
}

/// VERSIONINFO resource: product name and version in the file properties. Code signing
/// (SignPath) checks these values against its artifact configuration, and binaries without
/// metadata are more likely to be flagged by antivirus heuristics. ASCII only (rc.exe codepage).
fn version_info() -> String {
    let version = std::env::var("CARGO_PKG_VERSION").expect("CARGO_PKG_VERSION");
    let mut parts = version
        .split(['.', '-', '+'])
        .map(|p| p.parse::<u16>().unwrap_or(0))
        .chain(std::iter::repeat(0));
    let (a, b, c) = (
        parts.next().unwrap_or(0),
        parts.next().unwrap_or(0),
        parts.next().unwrap_or(0),
    );
    format!(
        r#"
1 VERSIONINFO
FILEVERSION {a},{b},{c},0
PRODUCTVERSION {a},{b},{c},0
FILEFLAGSMASK 0x3fL
FILEFLAGS 0x0L
FILEOS 0x40004L
FILETYPE 0x1L
FILESUBTYPE 0x0L
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "040904b0"
    BEGIN
      VALUE "CompanyName", "Erik van de Blaak"
      VALUE "FileDescription", "ForgeTerm"
      VALUE "FileVersion", "{version}"
      VALUE "InternalName", "forgeterm"
      VALUE "LegalCopyright", "(c) Erik van de Blaak - MIT OR Apache-2.0"
      VALUE "OriginalFilename", "forgeterm.exe"
      VALUE "ProductName", "ForgeTerm"
      VALUE "ProductVersion", "{version}"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x409, 1200
  END
END
"#
    )
}
