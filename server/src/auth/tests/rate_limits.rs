use std::net::IpAddr;

use crate::auth::address::Address;
use crate::auth::limits::{LinkRefusal, SignInCaps, SignInLimits};

/// So high that only the cap a test lowers can refuse.
const FAR: u32 = 1000;

fn caps() -> SignInCaps {
    SignInCaps {
        links_per_email_per_hour: FAR,
        links_per_ip_per_hour: FAR,
        links_per_ip_per_day: FAR,
        mails_per_day: FAR,
        sign_ins_per_ip_per_hour: FAR,
        new_accounts_per_ip_per_day: FAR,
    }
}

fn link(limits: &SignInLimits, address: &str, ip: &str) -> Result<(), LinkRefusal> {
    limits.link(&Address::parse(address).unwrap(), ip.parse().unwrap())
}

#[test]
fn links_are_limited_per_mailbox_whatever_the_ip_and_the_alias() {
    let limits = SignInLimits::new(&SignInCaps {
        links_per_email_per_hour: 2,
        ..caps()
    });

    assert_eq!(link(&limits, "camille@example.fr", "192.0.2.1"), Ok(()));
    assert_eq!(link(&limits, "camille+1@example.fr", "192.0.2.2"), Ok(()));
    assert_eq!(
        link(&limits, "camille+2@example.fr", "192.0.2.3"),
        Err(LinkRefusal::TooOften)
    );
    assert_eq!(link(&limits, "dominique@example.fr", "192.0.2.1"), Ok(()));
}

#[test]
fn links_are_limited_per_ip_and_per_day_whatever_the_address() {
    let limits = SignInLimits::new(&SignInCaps {
        links_per_ip_per_day: 2,
        ..caps()
    });

    assert_eq!(link(&limits, "a@example.fr", "192.0.2.1"), Ok(()));
    assert_eq!(link(&limits, "b@example.fr", "192.0.2.1"), Ok(()));
    assert_eq!(link(&limits, "c@example.fr", "192.0.2.1"), Err(LinkRefusal::TooOften));
    assert_eq!(link(&limits, "c@example.fr", "192.0.2.2"), Ok(()));
}

#[test]
fn the_e_mails_of_the_day_run_out_for_everyone() {
    let limits = SignInLimits::new(&SignInCaps {
        mails_per_day: 2,
        links_per_email_per_hour: 1,
        ..caps()
    });

    assert_eq!(link(&limits, "a@example.fr", "192.0.2.1"), Ok(()));
    assert_eq!(
        link(&limits, "a@example.fr", "192.0.2.1"),
        Err(LinkRefusal::TooOften),
        "a refusal takes no e-mail"
    );
    assert_eq!(link(&limits, "b@example.fr", "192.0.2.2"), Ok(()));
    assert_eq!(link(&limits, "c@example.fr", "192.0.2.3"), Err(LinkRefusal::NoMailLeft));
}

#[test]
fn an_ipv6_subscriber_counts_as_one_address() {
    let limits = SignInLimits::new(&SignInCaps {
        new_accounts_per_ip_per_day: 1,
        ..caps()
    });
    let allowed = |ip: &str| limits.new_account(ip.parse::<IpAddr>().unwrap());

    assert!(allowed("2001:db8:1:2::1"));
    assert!(!allowed("2001:db8:1:2:ffff::9"), "same /64");
    assert!(allowed("2001:db8:1:3::1"), "next /64");
    assert!(allowed("192.0.2.1"));
    assert!(!allowed("::ffff:192.0.2.1"), "the same IPv4, mapped");
}
