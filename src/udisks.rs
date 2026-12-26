// SPDX-License-Identifier: GPL-3.0-or-later

//! What UDisks, the system's disk service, knows about the drives.

use std::collections::HashMap;
use std::ffi::OsString;
use std::fmt;
use std::os::unix::ffi::OsStringExt;
use std::path::PathBuf;
use std::time::Duration;

use zbus::fdo::ObjectManagerProxy;
use zbus::{OwnedVariant, Variant};

const SERVICE: &str = "org.freedesktop.UDisks2";
const ROOT: &str = "/org/freedesktop/UDisks2";

/// How long UDisks may take to answer. A drive that has to spin up can take several seconds.
const PATIENCE: Duration = Duration::from_secs(30);

/// Why the drives could not be read.
#[derive(Debug)]
pub enum Error {
    /// UDisks is not installed, or its service cannot be started.
    Missing,
    /// The system bus or UDisks gave another error.
    Bus(zbus::Error),
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Missing => write!(
                f,
                "UDisks is not installed or cannot start. Homeport needs it; the package is often called udisks2."
            ),
            Self::Bus(error) => write!(f, "UDisks did not answer: {error}"),
        }
    }
}

impl std::error::Error for Error {}

impl From<zbus::Error> for Error {
    fn from(error: zbus::Error) -> Self {
        use zbus::fdo::Error::{NameHasNoOwner, ServiceUnknown};
        match &error {
            // The bus has never heard of it, or is not able to start it.
            zbus::Error::FDO(inner) if matches!(**inner, ServiceUnknown(_) | NameHasNoOwner(_)) => Self::Missing,
            _ => Self::Bus(error),
        }
    }
}

/// The properties of one interface of an object, by name.
pub type Properties = HashMap<String, OwnedVariant>;

/// Every object of UDisks: path, then interface without its common prefix (such as `Block`), then property.
#[derive(Debug, Default)]
pub struct Objects(pub HashMap<String, HashMap<String, Properties>>);

impl Objects {
    /// Ask UDisks for all its objects.
    pub fn read() -> Result<Self, Error> {
        let objects = zbus::block_on(async {
            let connection = zbus::connection::Builder::system()
                .method_timeout(PATIENCE)
                .build()
                .await?;
            let manager = ObjectManagerProxy::builder(&connection)
                .destination(SERVICE)
                .path(ROOT)
                .build()
                .await?;
            manager.get_managed_objects().await.map_err(zbus::Error::from)
        })?;
        let prefix = format!("{SERVICE}.");
        let short = |name: &str| name.strip_prefix(&prefix).unwrap_or(name).to_owned();
        Ok(Self(
            objects
                .into_iter()
                .map(|(path, interfaces)| {
                    let interfaces = interfaces
                        .into_iter()
                        .map(|(name, properties)| (short(name.as_str()), properties));
                    (path.as_str().to_owned(), interfaces.collect())
                })
                .collect(),
        ))
    }

    /// The interface of the object at a path, if it has it.
    pub fn interface(&self, path: &str, interface: &str) -> Option<Interface<'_>> {
        self.0.get(path)?.get(interface).map(Interface)
    }

    /// Every object with an interface, as path and interface.
    pub fn with<'a>(&'a self, interface: &'a str) -> impl Iterator<Item = (&'a str, Interface<'a>)> {
        self.0
            .iter()
            .filter_map(move |(path, all)| Some((path.as_str(), Interface(all.get(interface)?))))
    }
}

/// One interface of an object. A property that is absent or of another type reads as empty.
#[derive(Clone, Copy, Debug)]
pub struct Interface<'a>(&'a Properties);

impl<'a> Interface<'a> {
    fn get(&self, name: &str) -> Option<&'a Variant<'static>> {
        self.0.get(name).map(|value| &**value)
    }

    /// A text or an object path.
    pub fn text(&self, name: &str) -> &'a str {
        match self.get(name) {
            Some(Variant::Str(text)) => text.as_str(),
            Some(Variant::ObjectPath(path)) => path.as_str(),
            _ => "",
        }
    }

    /// The object path of a property, or nothing for `/`, which UDisks uses for "none".
    pub fn object(&self, name: &str) -> Option<&'a str> {
        Some(self.text(name)).filter(|path| !matches!(*path, "" | "/"))
    }

    /// A yes or no.
    pub fn flag(&self, name: &str) -> bool {
        matches!(self.get(name), Some(Variant::Bool(true)))
    }

    /// A whole number, with or without a sign.
    pub fn number(&self, name: &str) -> i128 {
        match self.get(name) {
            Some(Variant::U64(number)) => (*number).into(),
            Some(Variant::I64(number)) => (*number).into(),
            Some(Variant::U32(number)) => (*number).into(),
            Some(Variant::I32(number)) => (*number).into(),
            _ => 0,
        }
    }

    /// A file name, which UDisks sends as bytes ending in a zero.
    pub fn path(&self, name: &str) -> PathBuf {
        self.get(name).and_then(file_name).unwrap_or_default()
    }

    /// A list of file names.
    pub fn paths(&self, name: &str) -> Vec<PathBuf> {
        match self.get(name) {
            Some(Variant::Array(names)) => names.inner().iter().filter_map(file_name).collect(),
            _ => Vec::new(),
        }
    }
}

fn file_name(value: &Variant<'_>) -> Option<PathBuf> {
    let Variant::Array(bytes) = value else { return None };
    let bytes = bytes.inner().iter().map_while(|byte| match byte {
        Variant::U8(0) => None,
        Variant::U8(byte) => Some(*byte),
        _ => None,
    });
    Some(PathBuf::from(OsString::from_vec(bytes.collect())))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_service_that_cannot_start_counts_as_missing() {
        for error in [
            zbus::fdo::Error::ServiceUnknown("x".into()),
            zbus::fdo::Error::NameHasNoOwner("x".into()),
        ] {
            assert!(matches!(Error::from(zbus::Error::from(error)), Error::Missing));
        }
        assert!(matches!(
            Error::from(zbus::Error::from(zbus::fdo::Error::NoReply("x".into()))),
            Error::Bus(_)
        ));
    }
}
