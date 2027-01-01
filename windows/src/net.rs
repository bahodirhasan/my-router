//! This computer's own links: cable and Wi-Fi, and how fast they are joined.
use serde::Serialize;
use std::net::Ipv4Addr;
use windows_sys::Win32::{NetworkManagement::IpHelper::*, Networking::WinSock::{AF_INET, SOCKADDR_IN}};

#[derive(Serialize, Debug, Clone)]
pub struct Link { pub cable: bool, pub mbps: u64, pub ip: String, pub used: bool }

/// Connected cards that have a gateway, so virtual ones are left out.
pub fn links() -> Vec<Link> { adapters().0 }

/// Every IP and MAC address of this computer, also of cards that are not connected now.
pub fn own_addresses() -> Vec<String> { adapters().1 }

fn adapters() -> (Vec<Link>, Vec<String>) {
    let (mut out, mut own) = (vec![], vec![]);
    unsafe {
        let mut best = 0u32;
        GetBestInterface(u32::from_ne_bytes([1, 1, 1, 1]), &mut best);
        let mut size = 32 * 1024u32;
        let mut buf: Vec<u64> = vec![];
        for _ in 0..3 {
            buf = vec![0; size as usize / 8 + 1];
            match GetAdaptersAddresses(AF_INET as u32, GAA_FLAG_INCLUDE_GATEWAYS, std::ptr::null(), buf.as_mut_ptr() as _, &mut size) {
                0 => break,
                111 => continue, // needs a larger buffer
                _ => return (out, own),
            }
        }
        let mut p = buf.as_ptr() as *const IP_ADAPTER_ADDRESSES_LH;
        while !p.is_null() {
            let a = &*p;
            if a.PhysicalAddressLength == 6 { own.push(a.PhysicalAddress[..6].iter().map(|b| format!("{b:02x}")).collect::<Vec<_>>().join(":")) }
            let mut u = a.FirstUnicastAddress;
            while !u.is_null() {
                let sa = (*u).Address.lpSockaddr as *const SOCKADDR_IN;
                own.push(Ipv4Addr::from((*sa).sin_addr.S_un.S_addr.to_ne_bytes()).to_string());
                u = (*u).Next;
            }
            if a.OperStatus == 1 && matches!(a.IfType, 6 | 71) && !a.FirstGatewayAddress.is_null() && !a.FirstUnicastAddress.is_null() {
                let sa = (*a.FirstUnicastAddress).Address.lpSockaddr as *const SOCKADDR_IN;
                let ip = Ipv4Addr::from((*sa).sin_addr.S_un.S_addr.to_ne_bytes());
                out.push(Link { cable: a.IfType == 6, mbps: [a.TransmitLinkSpeed, a.ReceiveLinkSpeed].into_iter().filter(|s| *s != u64::MAX).max().unwrap_or(0) / 1_000_000 /* MAX means unknown */, ip: ip.to_string(), used: a.Anonymous1.Anonymous.IfIndex == best });
            }
            p = a.Next;
        }
    }
    out.sort_by_key(|l| !l.cable);
    (out, own)
}
