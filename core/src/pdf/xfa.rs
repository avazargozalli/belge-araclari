//! Recognizes XFA forms. A dynamic XFA form keeps its real pages in an XML template; the PDF
//! itself holds one "please wait" page, which is all ordinary readers show.

use lopdf::{Document, Object};

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Xfa {
    /// An ordinary PDF.
    None,
    /// Has an XFA packet but also real pages (a static form).
    Static,
    /// Readers must lay the form out themselves (`NeedsRendering`).
    Dynamic,
}

pub fn kind(bytes: &[u8]) -> Xfa {
    let Ok(doc) = Document::load_mem(bytes) else { return Xfa::None };
    let Ok(catalog) = doc.catalog() else { return Xfa::None };
    let resolve = |o: &Object| doc.dereference(o).map(|(_, o)| o.clone()).ok();
    let form = catalog.get(b"AcroForm").ok().and_then(resolve);
    let has_xfa = matches!(&form, Some(Object::Dictionary(d)) if d.get(b"XFA").ok().and_then(resolve).is_some_and(|x| matches!(x, Object::Array(_) | Object::Stream(_))));
    if !has_xfa {
        return Xfa::None;
    }
    let needs = catalog.get(b"NeedsRendering").ok().and_then(resolve).and_then(|o| o.as_bool().ok()).unwrap_or(false);
    if needs || doc.get_pages().len() <= 1 { Xfa::Dynamic } else { Xfa::Static }
}
