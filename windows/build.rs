fn main() {
    println!("cargo:rerun-if-changed=icon.ico");
    let mut res = winresource::WindowsResource::new();
    res.set_icon("icon.ico").set("ProductName", "My Router").set("FileDescription", "My Router");
    res.compile().expect("could not embed the icon");
}
