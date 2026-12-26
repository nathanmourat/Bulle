//! Icône et nom du programme Windows, posés seulement quand on construit sur Windows.
fn main() {
    println!("cargo:rerun-if-changed=paquets/bulle.ico");
    #[cfg(windows)] { let mut r = winresource::WindowsResource::new(); r.set_icon("paquets/bulle.ico").set("ProductName", "Bulle").set("FileDescription", "Bulle"); if let Err(e) = r.compile() { println!("cargo:warning=icône : {e}") } }
}
