#!/usr/bin/env python3
"""Prepare a one-time, local Termius import for GlassDo.

Requires the independently maintained termius-export package. This script reads
Termius data and never changes it. The temporary file containing passwords is
mode 0600; GlassDo imports those passwords into its own Keychain items and
removes that file on the next launch of the Servers page.
"""

from __future__ import annotations

import hashlib
import base64
import json
import os
import pathlib
import subprocess
import sys
import tempfile

from termius_export.crypto import Decryptor
from termius_export.normalize import build_model
from termius_export.source import locate_leveldb, read_tables
from ccl_chromium_reader import ccl_chromium_indexeddb as ccl


def write_private(path: pathlib.Path, data: bytes) -> None:
    fd, temporary = tempfile.mkstemp(prefix=".import-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as output:
            output.write(data)
            output.flush()
            os.fsync(output.fileno())
        os.chmod(temporary, 0o600)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def item_id(value: object) -> str:
    return "termius-" + hashlib.sha256(str(value).encode("utf-8")).hexdigest()[:32]


def main() -> int:
    os.umask(0o077)
    source = pathlib.Path.home() / "Library/Application Support/Termius"
    destination = pathlib.Path.home() / "Library/Application Support/GlassDo/Remote"
    pending = destination / "pending-import.json"
    if pending.exists():
        print("Önceki Termius aktarımı hâlâ bekliyor; GlassDo'daki Sunucular sayfasını açın.", file=sys.stderr)
        return 2

    tables = read_tables(locate_leveldb(source))
    result = subprocess.run(
        ["/usr/bin/security", "find-generic-password", "-s", "Termius", "-a", "localKey", "-w"],
        capture_output=True, text=True, timeout=90, check=False,
    )
    if result.returncode != 0:
        print("Termius kasa anahtarı Keychain'den okunamadı.", file=sys.stderr)
        return 2
    decryptor = Decryptor.from_base64(result.stdout.strip())
    model = build_model(tables, decryptor, source_info={})
    del result

    leveldb = ccl.WrappedIndexDB(locate_leveldb(source))
    history_by_id = {}
    if "history_commands" in {database.name for database in leveldb.database_ids}:
        history_db = leveldb["history_commands"]
        history_store = history_db[list(history_db.object_store_names)[0]]
        for record in history_store.iterate_records():
            if not isinstance(record.value, dict):
                continue
            row = decryptor.walk(record.value)
            record_id = row.get("local_id")
            command = row.get("script")
            if record_id is None or not isinstance(command, str) or not command:
                continue
            history_by_id[str(record_id)] = {
                "id": item_id(f"history:{record_id}"),
                "command": command,
                "completedAt": str(row["completed_at"]) if row.get("completed_at") is not None else None,
                "exitCode": row.get("exit_code") if isinstance(row.get("exit_code"), int) else None,
            }

    log_directory = source / "session-logs-v2"
    session_logs = {
        path.name: base64.b64encode(path.read_bytes()).decode("ascii")
        for path in sorted(log_directory.glob("*.log")) if path.is_file()
    } if log_directory.exists() else {}

    destination.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(destination, 0o700)
    private_keys: dict[str, str] = {}
    key_passphrases: dict[str, str] = {}
    for key in model.keys:
        if not key.private_key:
            continue
        imported_id = item_id(key.id)
        private_keys[imported_id] = key.private_key.rstrip("\n") + "\n"
        if key.passphrase:
            key_passphrases[imported_id] = key.passphrase

    hosts = []
    passwords = {}
    for host in model.hosts:
        host_id = item_id(host.id)
        key_id = item_id(host.key.id) if host.key else None
        hosts.append({
            "id": host_id,
            "label": host.label,
            "address": host.address,
            "port": host.port,
            "username": host.username,
            "group": host.group,
            "tags": host.tags,
            "identityFile": None,
            "identityKeyID": key_id if key_id in private_keys else None,
            "agentForward": host.agent_forward,
            "forwards": [
                {
                    "id": item_id(f"{host.id}:{index}"),
                    "kind": forward.type.lower(),
                    "bindAddress": forward.bound_address,
                    "localPort": forward.local_port,
                    "targetHost": forward.target_host,
                    "targetPort": forward.target_port,
                }
                for index, forward in enumerate(host.forwards)
            ],
        })
        if host.password:
            passwords[host_id] = host.password

    known_hosts = destination / "known_hosts"
    existing_lines = known_hosts.read_text(encoding="utf-8").splitlines() if known_hosts.exists() else []
    merged_lines = list(dict.fromkeys(existing_lines + [entry.to_line() for entry in model.known_hosts]))
    write_private(known_hosts, ("\n".join(merged_lines) + "\n").encode("utf-8"))

    payload = {
        "snapshot": {"version": 1, "hosts": hosts, "snippets": []},
        "passwords": passwords,
        "privateKeys": private_keys,
        "keyPassphrases": key_passphrases,
        "legacyArchive": {
            "history": list(history_by_id.values()),
            "sessionLogs": session_logs,
        },
    }
    write_private(pending, json.dumps(payload, ensure_ascii=False).encode("utf-8"))
    print(f"Hazır: {len(hosts)} sunucu, {len(private_keys)} anahtar, {len(key_passphrases)} anahtar parolası, {len(passwords)} sunucu parolası, {len(model.known_hosts)} bilinen sunucu anahtarı, {len(history_by_id)} geçmiş komut, {len(session_logs)} oturum günlüğü.")
    print("GlassDo'nun Sunucular sayfası açıldığında parolalar Keychain'e alınacak ve geçici dosya silinecek.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
