#![forbid(unsafe_code)]

use aegis_reader::{
    bip68_next_block_eligible, evaluate_authority_firewall, evaluate_proposal, EvalContext, Order,
    PayloadTag, Policy,
};
use std::env;
use std::process;

fn parse_u64(s: &str) -> u64 {
    s.parse::<u64>().unwrap_or_else(|_| process::exit(2))
}

fn parse_bool(s: &str) -> bool {
    match s {
        "true" | "1" => true,
        "false" | "0" => false,
        _ => process::exit(2),
    }
}

fn parse_u64_list(s: &str) -> Vec<u64> {
    if s.is_empty() || s == "-" {
        return Vec::new();
    }
    s.split(',').map(parse_u64).collect()
}

fn parse_order(s: &str) -> Order {
    // Format: id:in1,in2:verified_in:matched_change
    let parts: Vec<&str> = s.split(':').collect();
    if parts.len() != 4 {
        process::exit(2);
    }
    Order {
        order_id: parse_u64(parts[0]),
        inputs: parse_u64_list(parts[1]),
        verified_input_sum: parse_u64(parts[2]),
        matched_owner_change: parse_u64(parts[3]),
    }
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let Some(mode) = args.first().map(String::as_str) else {
        process::exit(2);
    };
    match mode {
        "trial" => {
            if args.len() != 19 {
                process::exit(2);
            }
            let pol = Policy {
                budget: parse_u64(&args[1]),
                reserve_floor: parse_u64(&args[2]),
                fee_cap: parse_u64(&args[3]),
                protected_outpoints: parse_u64_list(&args[4]),
            };
            let live_orders = if args[18] == "-" || args[18].is_empty() {
                Vec::new()
            } else {
                args[18].split(';').map(parse_order).collect()
            };
            let ctx = EvalContext {
                in_profile: parse_bool(&args[5]),
                minimal_encoding: parse_bool(&args[6]),
                prevout_verified: parse_bool(&args[7]),
                prevout_consistent: parse_bool(&args[8]),
                recipient_matches: parse_bool(&args[9]),
                change_script_matches: parse_bool(&args[10]),
                change_control_known: parse_bool(&args[11]),
                fee_known: parse_bool(&args[12]),
                fee_sats: parse_u64(&args[13]),
                inventory_complete: parse_bool(&args[14]),
                within_order_cap: parse_bool(&args[15]),
                snapshot_balance: parse_u64(&args[16]),
                settled_paid: {
                    let Some((paid_s, _)) = args[17].split_once('/') else {
                        process::exit(2);
                    };
                    parse_u64(paid_s)
                },
                candidate: {
                    let Some((_, cand_s)) = args[17].split_once('/') else {
                        process::exit(2);
                    };
                    parse_order(cand_s)
                },
                live_orders,
            };
            let fmt_opt = |v: Option<u64>| match v {
                Some(n) => n.to_string(),
                None => "null".to_string(),
            };
            let rep = evaluate_proposal(&pol, &ctx);
            println!(
                "{}|{}|{}|{}|{}|{}",
                rep.verdict.as_str(),
                fmt_opt(rep.candidate_debit),
                fmt_opt(rep.before),
                fmt_opt(rep.if_authorized),
                fmt_opt(rep.further_if_confirmed),
                fmt_opt(rep.minimum_retained)
            );
        }
        "firewall" => {
            if args.len() != 7 {
                process::exit(2);
            }
            let tag = if let Some(rest) = args[6].strip_prefix("BOUNDED_TRANSFER:") {
                PayloadTag::BoundedValueTransfer {
                    max_spend_height: parse_u64(rest),
                }
            } else {
                match args[6].as_str() {
                    "EIP7702_0x05" => PayloadTag::Eip7702Delegation0x05,
                    "DELEGATECALL_WRITE" => PayloadTag::DelegatecallStorageWrite,
                    "UNBOUNDED_DURABLE_NONCE" => PayloadTag::UnboundedDurableNonce,
                    "REVERTING_ERC1271" => PayloadTag::RevertingErc1271Staticcall,
                    _ => PayloadTag::UnknownExtension,
                }
            };
            let v = evaluate_authority_firewall(
                parse_u64(&args[1]),
                parse_u64(&args[2]),
                parse_u64(&args[3]),
                parse_u64(&args[4]),
                parse_u64(&args[5]),
                tag,
            );
            println!("{}", v.as_str());
        }
        "bip68" => {
            if args.len() != 4 {
                process::exit(2);
            }
            match bip68_next_block_eligible(
                parse_u64(&args[1]),
                parse_u64(&args[2]),
                parse_u64(&args[3]),
            ) {
                Some(b) => println!("{}", if b { "true" } else { "false" }),
                None => process::exit(2),
            }
        }
        _ => process::exit(2),
    }
}
