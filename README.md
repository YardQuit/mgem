# Homeport

Homeport brings your drives along to a freshly installed Linux system. It lists
the drives in the computer, unlocks the encrypted ones, and sets them up to be
mounted at every boot: one as `/home`, others wherever you want them.

It is at an early stage. So far it can show the drives and mount points, and it
changes nothing:

    homeport list
    homeport list --json

It needs UDisks, which desktop systems normally have. `cargo build --release`
builds it.

## License

Homeport is free software under the [GNU General Public License](LICENSE),
version 3 or any later version.
