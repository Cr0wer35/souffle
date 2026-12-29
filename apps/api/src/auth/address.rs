//! An e-mail address, and the mailbox behind it: `x+1@`, `x+2@` and, at Gmail, `x.y@` all reach the same person.

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Address {
    /// As typed, trimmed and lowercased: where e-mails go.
    pub email: String,
    /// Without `+tag`, without dots at Gmail: what tells one person from another.
    pub mailbox: String,
}

impl Address {
    /// `None` when it cannot be an address.
    pub fn parse(raw: &str) -> Option<Self> {
        let email = raw.trim().to_lowercase();
        let (local, domain) = email.split_once('@')?;
        let mailbox = mailbox(local, domain)?;
        let plausible = domain.contains('.')
            && domain.split('.').all(|part| !part.is_empty())
            && !domain.contains('@')
            && email.len() <= 254
            // Permis entre guillemets seulement, que personne n'utilise : ici, une autre écriture de la même boîte, donc un autre essai.
            && !email.chars().any(|c| c.is_whitespace() || c.is_control() || r#"<>()[]\,;:""#.contains(c));
        plausible.then_some(Self { email, mailbox })
    }
}

/// `None` when nothing is left before the `@`.
fn mailbox(local: &str, domain: &str) -> Option<String> {
    let name = local.split('+').next().unwrap_or(local);
    let (name, domain) = match domain {
        "gmail.com" | "googlemail.com" => (name.replace('.', ""), "gmail.com"),
        _ => (name.to_owned(), domain),
    };
    (!name.is_empty()).then(|| format!("{name}@{domain}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mailbox_of(raw: &str) -> Option<String> {
        Address::parse(raw).map(|address| address.mailbox)
    }

    #[test]
    fn one_mailbox_however_it_is_written() {
        for raw in [
            "camille@example.fr",
            " Camille@Example.fr\n",
            "camille+1@example.fr",
            "camille+a+b@example.fr",
        ] {
            assert_eq!(mailbox_of(raw).as_deref(), Some("camille@example.fr"), "{raw}");
        }
        for raw in ["c.a.mille@gmail.com", "camille+x@googlemail.com"] {
            assert_eq!(mailbox_of(raw).as_deref(), Some("camille@gmail.com"), "{raw}");
        }
    }

    #[test]
    fn dots_matter_outside_gmail() {
        assert_eq!(mailbox_of("a.b@example.fr").as_deref(), Some("a.b@example.fr"));
    }

    #[test]
    fn the_e_mail_goes_where_it_was_asked() {
        let address = Address::parse(" Camille.M+souffle@Gmail.com ").unwrap();
        assert_eq!(address.email, "camille.m+souffle@gmail.com");
    }

    #[test]
    fn what_cannot_be_an_address_is_refused() {
        for raw in [
            "",
            "camille",
            "@example.fr",
            "+tag@example.fr",
            "..@gmail.com",
            "a@b",
            "a@.fr",
            "a@b.",
            "a@b@c.fr",
            "a b@example.fr",
            "<a@example.fr>",
            "a@example.fr>",
            "a,c@example.fr",
            "a;c@example.fr",
            "\"a\"@example.fr",
            "a(b)@example.fr",
        ] {
            assert_eq!(Address::parse(raw), None, "{raw:?}");
        }
    }

    #[test]
    fn a_domain_with_an_empty_part_is_refused() {
        for raw in ["a@b..fr", "a@b...fr", "a@b.c..fr", "a@..fr", "a@b.."] {
            assert_eq!(Address::parse(raw), None, "{raw:?}");
        }
        for raw in ["a@b.fr", "a@b.c.fr"] {
            assert_eq!(mailbox_of(raw).as_deref(), Some(raw));
        }
    }
}
