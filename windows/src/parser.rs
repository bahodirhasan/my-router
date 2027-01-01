//! Reads the `new Ctor("a","b",...)` data that the router writes into its pages.

/// Arguments of every call to `ctor` (string, number and word literals only).
pub fn calls(ctor: &str, text: &str) -> Vec<Vec<String>> {
    let needle = format!("new {ctor}(");
    let mut out = vec![];
    let mut rest = text;
    while let Some(p) = rest.find(&needle) {
        rest = &rest[p + needle.len()..];
        let (args, used) = arguments(rest);
        rest = &rest[used..];
        if args.iter().any(|a| !a.is_empty()) {
            out.push(args);
        }
    }
    out
}

/// Reads up to the closing bracket. Returns the arguments and the number of bytes read.
fn arguments(s: &str) -> (Vec<String>, usize) {
    let mut args = vec![];
    let mut it = s.char_indices().peekable();
    while let Some((i, c)) = it.next() {
        match c {
            ')' => return (args, i + 1),
            '"' | '\'' => {
                let mut v = Text::default();
                while let Some((_, c2)) = it.next() {
                    if c2 == c {
                        break;
                    }
                    if c2 != '\\' {
                        v.push(c2);
                        continue;
                    }
                    match it.next() {
                        Some((_, 'x')) => {
                            let hex: String = (0..2).filter_map(|_| it.next_if(|x| x.1.is_ascii_hexdigit()).map(|x| x.1)).collect();
                            if let Ok(b) = u8::from_str_radix(&hex, 16) {
                                v.byte(b)
                            }
                        }
                        Some((_, 'n')) => v.push('\n'),
                        Some((_, 't')) => v.push('\t'),
                        Some((_, o)) => v.push(o),
                        None => break,
                    }
                }
                args.push(v.finish());
            }
            c if c.is_alphanumeric() || c == '-' => {
                let mut v = c.to_string();
                while let Some((_, n)) = it.next_if(|x| x.1.is_alphanumeric() || matches!(x.1, '.' | '-' | '_')) {
                    v.push(n);
                }
                args.push(v);
            }
            _ => {}
        }
    }
    (args, s.len())
}

/// Collects text where non-Latin letters may arrive as UTF-8 bytes written `\xNN`.
#[derive(Default)]
struct Text {
    done: String,
    bytes: Vec<u8>,
}
impl Text {
    fn byte(&mut self, b: u8) {
        self.bytes.push(b)
    }
    fn push(&mut self, c: char) {
        self.flush();
        self.done.push(c)
    }
    fn flush(&mut self) {
        let b = std::mem::take(&mut self.bytes);
        match String::from_utf8(b) {
            Ok(s) => self.done.push_str(&s),
            Err(e) => self.done.extend(e.into_bytes().iter().map(|&b| b as char)),
        }
    }
    fn finish(mut self) -> String {
        self.flush();
        self.done
    }
}

/// Value of `var name = '...'`.
pub fn variable(name: &str, text: &str) -> Option<String> {
    for (i, _) in text.match_indices(name) {
        let before = &text[..i];
        let head = before.trim_end();
        if head.len() == before.len() || !head.ends_with("var") {
            continue;
        }
        if let Some(v) = text[i + name.len()..].trim_start().strip_prefix('=') {
            let v = v.trim_start().trim_start_matches(['\'', '"']);
            return Some(v.split(['\'', '"', ';', '\n']).next().unwrap_or("").trim().to_string());
        }
    }
    None
}

/// The one-time token hidden in every page with a form.
pub fn token(html: &str) -> Option<String> {
    let rest = &html[html.find("id=\"hwonttoken\"")? + 15..];
    let v = rest.trim_start().strip_prefix("value=\"")?;
    v.split('"').next().filter(|t| !t.is_empty()).map(String::from)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reads_calls() {
        let t = r#"var a = new Array(new D("a\x2e1",'b',12,null,""),new D("x","(y)","-3.5"),null); new D("","")"#;
        assert_eq!(calls("D", t), vec![vec!["a.1", "b", "12", "null", ""], vec!["x", "(y)", "-3.5"]]);
    }
    #[test]
    fn reads_escaped_names() {
        assert_eq!(calls("D", r#"new D("\xd0\x94\xd0\xbe\xd0\xbc \x26 \xe9")"#)[0][0], "Дом & é");
    }
    #[test]
    fn survives_cut_off_pages() {
        assert_eq!(calls("D", "new D(\"abc"), vec![vec!["abc"]]);
        assert_eq!(calls("D", "new D(\"abc\\x"), vec![vec!["abc"]]);
        assert!(calls("D", "new D(").is_empty());
    }
    #[test]
    fn reads_variables_and_token() {
        assert_eq!(variable("Mode", "var curMode='5'; var Mode = '0';").as_deref(), Some("0"));
        assert_eq!(variable("enableFilter", "var  enableFilter=\"1\";").as_deref(), Some("1"));
        assert_eq!(token(r#"<input type="hidden" id="hwonttoken" value="abc123">"#).as_deref(), Some("abc123"));
        assert_eq!(token("nothing"), None);
    }
}
