package iac.security

import rego.v1

admin_ports := {22, 3389, 3306}
public_cidrs := {"0.0.0.0/0", "::/0"}

deny contains msg if {
    some rule in input.ingress
    rule.cidr in public_cidrs
    rule.protocol in {"tcp", "-1"}
    some port in admin_ports
    port_covered(rule, port)
    msg := sprintf("Public access to TCP port %d from %s", [port, rule.cidr])
}

port_covered(rule, port) if {
    rule.protocol == "tcp"
    rule.from_port <= port
    port <= rule.to_port
}

port_covered(rule, _) if {
    rule.protocol == "-1"
}

deny contains msg if {
    some bucket in input.buckets
    object.get(bucket, "public_block", false) != true
    msg := sprintf("Public access block is incomplete for bucket %s", [bucket.name])
}
