// SPDX-License-Identifier: GPL-3.0-only
//! Thin, owned-string ABI over the unmodified Clash Verge subscription crate.
use clash_verge_subscription::{decode_subscription, decode_subscription_link};
use http::HeaderMap;
use std::ffi::{CStr, CString, c_char};
use url::Url;

fn field(value: &str) -> String {
    value.chars().filter(|c| !c.is_control()).take(512).collect()
}

fn parse(url: &str, disposition: &str, interval: &str, usage: &str, body: Option<&str>) -> Option<String> {
    let url = Url::parse(url).ok()?;
    let Some(body) = body else {
        let link = decode_subscription_link(&url)?;
        let target = Url::parse(&link.url).ok()?;
        if !matches!(target.scheme(), "https" | "http") || target.host_str().is_none() { return None; }
        return Some(format!("{}\n{}", field(link.name.as_deref().unwrap_or("")), target.as_str()));
    };
    let mut headers = HeaderMap::new();
    for (key, value) in [
        ("content-disposition", disposition),
        ("profile-update-interval", interval),
        ("subscription-userinfo", usage),
    ] {
        if !value.is_empty() && let Ok(header) = value.parse() { headers.insert(key, header); }
    }
    let doc = decode_subscription(&url, &headers, body).ok()?;
    // Never display a token inferred from a URL path. Only use explicit UI names or a filename header.
    let name = if disposition.to_ascii_lowercase().contains("filename") {
        field(doc.filename.as_deref().unwrap_or(""))
    } else { String::new() };
    let mut s = format!("{}\n{}", name, doc.update_interval_minutes.unwrap_or(0));
    if let Some(u) = doc.usage { s.push_str(&format!("\n{}\n{}\n{}\n{}",u.upload,u.download,u.total,u.expire)); }
    Some(s)
}

/// # Safety
/// Input pointers reference NUL-terminated UTF-8 strings for this call. A null body requests link decoding.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vf_decode(url: *const c_char, cd: *const c_char, interval: *const c_char, usage: *const c_char, body: *const c_char) -> *mut c_char {
    let result = (|| {
        let s = |p| unsafe { CStr::from_ptr(p) }.to_str().ok();
        if url.is_null() || cd.is_null() || interval.is_null() || usage.is_null() { return None; }
        let text = if body.is_null() { None } else { Some(s(body)?) };
        let out = parse(s(url)?, s(cd)?, s(interval)?, s(usage)?, text)?;
        CString::new(out).ok()
    })();
    result.map_or(std::ptr::null_mut(), CString::into_raw)
}

/// # Safety
/// Only pass the result of vf_decode. Free exactly once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vf_free(s: *mut c_char) {
    if !s.is_null() { drop(unsafe { CString::from_raw(s) }); }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn subscription() {
        let u = "https://example.invalid/private";
        assert_eq!(parse(u,"","8","upload=42; download=11; total=100; expire=300",Some("proxies: []")).as_deref(),Some("\n480\n42\n11\n100\n300"));
        assert_eq!(parse(u,"attachment; filename=\"Tokyo.yaml\"","","",Some("proxy-providers: {}")).as_deref(),Some("Tokyo.yaml\n0"));
        assert_eq!(parse(u,"","","",Some("other: []")),None);
    }
    #[test]
    fn wrapped_links() {
        assert_eq!(parse("clash://install-config?name=Lab&url=https%3A%2F%2Fexample.invalid%2F", "", "", "", None).as_deref(),Some("Lab\nhttps://example.invalid/"));
        assert_eq!(parse("clash://install-config?url=file:///bad", "", "", "", None),None);
    }
}
