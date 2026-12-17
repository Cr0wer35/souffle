#!/usr/bin/env bash
# Proves image.py without Docker, on image archives forged here: what it refuses, and that the archive it writes for
# `docker load` holds the image's config and layers under one name, the expected one, whatever else image.tar said.
# test.sh runs it first, then proves the same refusals through SSH and a real `docker load`; CI runs it at every push.
# Usage: deploy/vps/test-image.sh (python3 on this machine).
set -euo pipefail
cd "$(dirname "$0")"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
tag=0123456789ab-202612151200
want="souffle-api:$tag"

check() { # check <what> <expected> <actual>
  if [ "$2" != "$3" ]; then
    echo "FAILED: $1: expected '$2', got '$3'" >&2
    sed 's/^/  | /' "$work/said" >&2 2>/dev/null || true
    exit 1
  fi
  echo "ok: $1"
}

# craft.py <kind> <out> <name:tag>: an image archive as `docker save` writes it, then bent as <kind> says.
cat >"$work/craft.py" <<'EOF'
import gzip, hashlib, io, json, os, sys, tarfile

kind, out, want = sys.argv[1:4]
CADDY = {"org.opencontainers.image.title": "Caddy", "org.opencontainers.image.version": "v2.11.9"}
TRAEFIK = {"traefik.http.routers.hijack.rule": "Host(`api.souffle.test`)"}


def packed(entries, records=None):  # [(name, type, data or link target)] -> the bytes of a tar; records: pax, on each
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w", format=tarfile.PAX_FORMAT if records else tarfile.GNU_FORMAT) as tar:
        for name, type_, content in entries:
            if type_ == RAW:  # blocks written as they are: what tarfile would not write
                tar.fileobj.write(content)
                tar.offset += len(content)
                continue
            info = tarfile.TarInfo(name)
            info.type, info.mode, info.pax_headers = type_, 0o644, records or {}
            if type_ in (tarfile.SYMTYPE, tarfile.LNKTYPE):
                info.linkname, content = content, b""
            info.size = len(content)
            tar.addfile(info, io.BytesIO(content))
    return buffer.getvalue()


def header(name, type_=tarfile.REGTYPE, **fields):  # one header block; fields: {offset in the block: bytes put there}
    info = tarfile.TarInfo(name)
    info.type, info.mode = type_, 0o644
    block = bytearray(info.tobuf(tarfile.GNU_FORMAT))
    for at, value in fields.items():
        block[int(at[2:]) : int(at[2:]) + len(value)] = value
    block[148:156] = b" " * 8
    block[148:156] = b"%06o\0 " % sum(block)
    return bytes(block)


def octal(number):
    return b"%011o\0" % number


FILE, LINK, HARD, FOLDER, RAW = tarfile.REGTYPE, tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.DIRTYPE, "raw"
NEGATIVE = b"\xff" * 11 + b"\xfc"  # -4, as tar writes a size in base 256
HUGE = 1 << 40
layer = packed([("srv/index.html", FILE, b"<p>souffle</p>")])
second = packed([("srv/second.html", FILE, b"<p>souffle</p>")])  # for the kinds that list two layers


def folders(count):  # a layer of empty folders: 512 bytes of tar each, and a block of disk once written
    return packed([("srv/%d" % number, FOLDER, b"") for number in range(count)])


# What Docker would write for these layers is not what they weigh in image.tar. The config lists a layer by the sha256
# of its plain tar, compressed or not in the archive.
squeezed = kind in ("layers-gzip", "layer-heavy", "layer-twice-gzip", "layer-zstd")
if kind == "layer-heavy":  # 2 MiB of zeros, a few kilobytes as a gzip
    layer = packed([("srv/big.bin", FILE, bytes(2 * 1024 * 1024))])
elif kind == "layer-zstd":  # what Python cannot open is not let through for Docker to open
    layer = b"\x28\xb5\x2f\xfd" + layer
elif kind == "layer-sparse":  # GNU's old sparse file: 512 bytes here, a terabyte once written
    layer = packed([("", RAW, header("srv/big.bin", tarfile.GNUTYPE_SPARSE, at124=octal(512), at386=octal(HUGE - 512) + octal(512), at483=octal(HUGE)) + b"x" * 512)])
elif kind == "layer-sparse-records":  # the same said in pax records, in the way Go reads and Python's tarfile does not
    sparse = {"major": "0", "minor": "0", "realsize": str(HUGE), "numblocks": "1", "offset": str(HUGE - 1), "numbytes": "1"}
    layer = packed([("srv/big.bin", FILE, b"x")], {"GNU.sparse." + key: value for key, value in sparse.items()})
elif kind == "layer-negative":
    layer = packed([("", RAW, header("srv/x", at124=NEGATIVE))])
elif kind == "layer-goes-on":  # the end of a tar, then more: tarfile stops there, another reader might not
    layer = layer[:1024] + bytes(512) + b"more".ljust(512, b"\0") + bytes(1024)
elif kind == "layers-heavier":  # one layer of 512 KiB, listed three times: Docker extracts it three times
    layer = packed([("srv/big.bin", FILE, os.urandom(512 * 1024))])
elif kind == "layer-folders":  # 150 KiB of tar, more than 1 MiB of disk
    layer = folders(300)
elif kind == "layer-entries":  # one entry more than all the layers may hold
    layer = folders(32769)
elif kind == "layers-entries":  # under that bound, then listed twice: Docker writes them twice
    layer = folders(20000)
diff = hashlib.sha256(layer).hexdigest()
# What the config says each layer is, in the order of the manifest.
diffs = [diff]
if kind == "diff-other":  # Docker may take a layer it has by this name, without reading the one sent
    diffs = [hashlib.sha256(second).hexdigest()]
elif kind == "diff-none":
    diffs = []
elif kind == "diff-order":
    diffs = [hashlib.sha256(second).hexdigest(), diff]
elif kind in ("layers-entries", "linked-layer"):
    diffs *= 2
elif kind == "layers-heavier":
    diffs *= 3
if squeezed:
    layer = gzip.compress(layer)
if kind == "layer-twice-gzip":
    layer = gzip.compress(layer)
settings = {"Cmd": ["caddy", "run"], "ExposedPorts": {"8080/tcp": {}}, "Labels": dict(CADDY)}
beside = ""  # raw JSON after "config" in the image config: what json.dumps cannot write (a key twice, two cases)
if kind == "label-traefik":
    settings["Labels"].update(TRAEFIK)
elif kind == "label-coolify":
    settings["Labels"]["coolify.managed"] = "true"
elif kind == "label-log-command":  # GitHub's runner obeys « ##[…] » wherever it stands in a line of the log
    settings["Labels"]["##[error]owned"] = "true"
elif kind == "label-two-cases":
    settings = '{"Labels": %s, "labels": %s}' % (json.dumps(CADDY), json.dumps(TRAEFIK))
elif kind == "label-twice":
    settings = '{"Labels": %s, "Labels": {}}' % json.dumps(TRAEFIK)
elif kind == "label-long-s":  # « Labelſ »: Go folds ſ to s, so Docker reads it as Labels
    settings = '{"Label\\u017f": %s}' % json.dumps(TRAEFIK)
elif kind == "volume":
    settings["Volumes"] = {"/srv": {}}
elif kind == "onbuild":
    settings["OnBuild"] = ["RUN id"]
elif kind == "config-two-cases":
    beside = ', "CONFIG": {"Labels": %s}' % json.dumps(TRAEFIK)
elif kind == "container-config":
    beside = ', "container_config": {"Labels": %s}' % json.dumps(TRAEFIK)
if not isinstance(settings, str):
    settings = json.dumps(settings)
config = '{"architecture": "amd64", "os": "linux", "config": %s%s, "rootfs": {"type": "layers", "diff_ids": %s}}'
config = (config % (settings, beside, json.dumps(["sha256:" + said for said in diffs]))).encode()
config_name = hashlib.sha256(config).hexdigest()

entry = {"Config": config_name + ".json", "RepoTags": [want], "Layers": ["aa/layer.tar"]}
others = [{"Config": config_name + ".json", "RepoTags": ["postgres:17"], "Layers": ["aa/layer.tar"]}]
entries = [
    (entry["Config"], FILE, config),
    ("aa/VERSION", FILE, b"1.0"),
    ("aa/layer.tar", FILE, layer),
    ("repositories", FILE, json.dumps({want.split(":")[0]: {want.split(":")[1]: "aa"}}).encode()),
]
manifest, after = None, []  # after: what comes after manifest.json, and so is extracted over it
if kind == "oci":  # as Docker 25 and later save it, and with an index and a `repositories` that name postgres:17
    entry["Config"], entry["Layers"] = "blobs/sha256/" + config_name, ["blobs/sha256/" + diff]
    index = {"schemaVersion": 2, "manifests": [{"digest": "sha256:" + diff, "annotations": {"io.containerd.image.name": "docker.io/library/postgres:17"}}]}
    entries = [
        ("blobs/sha256/" + config_name, FILE, config),
        ("blobs/sha256/" + diff, FILE, layer),
        ("index.json", FILE, json.dumps(index).encode()),
        ("oci-layout", FILE, b'{"imageLayoutVersion": "1.0.0"}'),
        ("repositories", FILE, b'{"postgres": {"17": "aa"}}'),
    ]
elif kind == "linked-layer":  # as Docker before 25 saved a layer used twice
    entry["Layers"].append("bb/layer.tar")
    entries.append(("bb/layer.tar", LINK, "../aa/layer.tar"))
elif kind == "link-beside":
    entries.append(("aa/again.tar", LINK, "layer.tar"))
elif kind == "other-tag":
    entry["RepoTags"] = ["souffle-api:0000000"]
elif kind == "two-tags":
    entry["RepoTags"].append("postgres:17")
elif kind == "two-images":
    manifest = json.dumps([entry] + others)
elif kind == "tags-two-cases":  # Go reads the last of the two, whatever its case
    manifest = json.dumps([entry])[:-2] + ', "repotags": ["postgres:17"]}]'
elif kind == "config-missing":
    entry["Config"] = "nowhere.json"
elif kind == "config-up":
    entry["Config"] = "../etc/passwd"
elif kind == "link-prefix":  # the classic loader extracts « x/manifest.json » through the link, over manifest.json
    after = [("x", LINK, "."), ("x/manifest.json", FILE, json.dumps(others).encode())]
elif kind == "hardlink-prefix":
    entries += [("x", HARD, "aa"), ("x/layer.tar", FILE, b"another layer")]
elif kind == "second-manifest":
    entries.append(("x/../manifest.json", FILE, json.dumps(others).encode()))
elif kind == "twice":
    entries.append(("./aa/layer.tar", FILE, b"another layer"))
elif kind == "absolute":
    entries.append(("/etc/cron.d/evil", FILE, b"x"))
elif kind == "device":
    entries.append(("null", tarfile.CHRTYPE, b""))
elif kind == "negative-size":
    entries.append(("", RAW, header("bb/layer.tar", at124=NEGATIVE)))
elif kind == "layers-heavier":
    entry["Layers"] *= 3
elif kind == "layers-entries":
    entry["Layers"] *= 2
elif kind == "diff-order":
    entry["Layers"].append("bb/layer.tar")
    entries.append(("bb/layer.tar", FILE, second))
elif kind == "log-command":  # a name that would write a workflow command on the public log
    entries.append(("../\n::error::owned", FILE, b"x"))
if kind != "no-manifest":
    entries.append(("manifest.json", FILE, (manifest or json.dumps([entry])).encode()))
entries += after
data = packed(entries)
if kind == "gzip":
    data = gzip.compress(data)
elif kind == "noise":
    data = os.urandom(4096)
open(out, "wb").write(data)
EOF

# read.py <archive> <image.tar>: what the archive written for `docker load` holds, in one line.
cat >"$work/read.py" <<'EOF'
import gzip, hashlib, json, sys, tarfile

with tarfile.open(sys.argv[1]) as tar:
    names = tar.getnames()
    kinds = {member.type for member in tar.getmembers()}
    (entry,) = json.load(tar.extractfile("manifest.json"))
    config = tar.extractfile(entry["Config"]).read()
    given = [tar.extractfile(name).read() for name in entry["Layers"]]
plain = [gzip.decompress(layer) for layer in given]
layers = [hashlib.sha256(layer).hexdigest() for layer in plain]
# A gzip whose blocks are stored as they are: ten bytes of header, five per block of 65535 at most, eight at the end.
ours = [len(layer) == 18 + len(inside) + 5 * max(1, -(-len(inside) // 65535)) for layer, inside in zip(given, plain)]
described = json.loads(config)
print("files: " + " ".join("config" if name == entry["Config"] else name for name in names))
print("plain files only: " + ("yes" if kinds == {tarfile.REGTYPE} else "no"))
print("named: " + " ".join(entry["RepoTags"]))
print("config named by its sha256: " + ("yes" if entry["Config"] == hashlib.sha256(config).hexdigest() + ".json" else "no"))
print("layers as the config lists them: " + ("yes" if ["sha256:" + layer for layer in layers] == described["rootfs"]["diff_ids"] else "no"))
print("each layer in a gzip of ours: " + ("yes" if all(ours) and all(layer[:11] in (b"\x1f\x8b\x08" + bytes(6) + b"\xff" + last for last in (b"\0", b"\1")) for layer in given) else "no"))
print("manifest keys: " + " ".join(sorted(entry)))
print("layers: " + " ".join(entry["Layers"]))
EOF

# verdict <kind> [MiB]: accepted or refused; the archive written in $work/out.tar, what was said in $work/said
verdict() {
  local status=0
  python3 -I "$work/craft.py" "$1" "$work/in.tar" "$want"
  # Its layers may weigh 1 MiB once opened, unless said otherwise: the forged ones are small.
  python3 -I image.py archive souffle-api "$tag" "$work/in.tar" "${2:-1}" >"$work/out.tar" 2>"$work/said" || status=$?
  case "$status" in 0) echo accepted ;; 3) echo refused ;; *) echo "status $status" ;; esac
}
says() { grep -q -- "$1" "$work/said" && echo yes || echo no; }
written() { python3 -I "$work/read.py" "$work/out.tar" | sed -n "s/^$1: //p"; }
refused() { # refused <kind> <what it must say> [MiB]
  check "refused: $1" refused "$(verdict "$1" "${3:-1}")"
  check "  says: $2" yes "$(says "$2")"
  check "  writes nothing for docker load" 0 "$(wc -c <"$work/out.tar" | tr -d ' ')"
  check "  in one line" 1 "$(wc -l <"$work/said" | tr -d ' ')"
  # The log is public and GitHub's runner reads it: « ::command:: » at the start of a line, « ##[command] » anywhere.
  check "  which GitHub's runner would not obey" no "$(grep -qE '^[[:space:]]*::|##\[' "$work/said" && echo yes || echo no)"
}

# --- What is accepted, and what Docker is then given ------------------------------------------------------------------

# layers-gzip: as a Docker that keeps its images in containerd saves them, each layer a gzip.
for kind in saved oci layers-gzip; do
  check "accepted: an image as docker save writes it ($kind)" accepted "$(verdict "$kind")"
  check "  three plain files for docker load" "config layer-0.tar.gz manifest.json yes" "$(written files) $(written 'plain files only')"
  check "  one name, the expected one" "$want" "$(written named)"
  check "  the config, byte for byte" yes "$(written 'config named by its sha256')"
  check "  the layers, the plain tar the config lists" yes "$(written 'layers as the config lists them')"
  # Docker tells a compressed layer by its first bytes: they are ours, whatever the layer begins with.
  check "  each inside a gzip of ours, nothing compressed" yes "$(written 'each layer in a gzip of ours')"
  check "  a manifest of ours" "Config Layers RepoTags" "$(written 'manifest keys')"
done
# `oci` also named postgres:17 in its index.json and its repositories: neither file is in what Docker is given.
check "accepted: a link beside the layers" accepted "$(verdict link-beside)"
check "  left behind" "config layer-0.tar.gz manifest.json" "$(written files)"
check "accepted: a layer saved as a link to another" accepted "$(verdict linked-layer)"
check "  written once" "config layer-0.tar.gz manifest.json" "$(written files)"
check "  listed twice" "layer-0.tar.gz layer-0.tar.gz" "$(written layers)"

# --- What an image may say (finding 1) ---------------------------------------------------------------------------------

refused label-traefik "label 'traefik.http.routers.hijack.rule'"
refused label-coolify "label 'coolify.managed'"
refused label-two-cases "twice, or in two cases"
refused label-twice "twice, or in two cases"
refused label-long-s "label 'traefik.http.routers.hijack.rule'"
refused config-two-cases "twice, or in two cases"
refused container-config "label 'traefik.http.routers.hijack.rule'"
refused volume "declares volumes"
refused onbuild "ONBUILD"

# --- The names it gives itself (finding 2) -----------------------------------------------------------------------------

refused link-prefix "'x/manifest.json' is named through the link 'x'"
refused hardlink-prefix "'x/layer.tar' is named through the link 'x'"
refused second-manifest "'x/../manifest.json' is absolute or goes up"
refused tags-two-cases "twice, or in two cases"
refused other-tag "not $want"
refused two-tags "not $want"
refused two-images "does not describe one image"
refused no-manifest "no manifest.json"
refused config-missing "'nowhere.json', not a file here"
refused config-up "the manifest names '../etc/passwd'"
refused twice "is there twice"
refused absolute "'/etc/cron.d/evil' is absolute or goes up"
refused device "'null' is no file, folder nor link"
refused gzip "unreadable (ReadError)"
refused noise "unreadable (ReadError)"
refused log-command "is absolute or goes up"
refused label-log-command "label '???error?owned'"
# An entry of negative size, in image.tar then in a layer: refused by name where Python reads such a header (3.11), and
# where its tarfile stops there without a word (3.12), for what is then missing or left after the last entry.
for kind in negative-size layer-negative; do
  check "refused: $kind" refused "$(verdict "$kind")"
  check "  writes nothing for docker load" 0 "$(wc -c <"$work/out.tar" | tr -d ' ')"
done

# --- What its layers weigh once written (third review) -----------------------------------------------------------------

refused layer-heavy "its layers weigh more than 1 MiB once opened"
refused layers-heavier "its layers weigh more than 1 MiB once opened"
refused layer-twice-gzip "the layer 'aa/layer.tar' is no tar, plain or in a gzip"
refused layer-zstd "the layer 'aa/layer.tar' is no tar, plain or in a gzip"
refused layer-sparse "the layer 'aa/layer.tar' holds a sparse file"
refused layer-sparse-records "the layer 'aa/layer.tar' holds a sparse file"
refused layer-goes-on "the layer 'aa/layer.tar' goes on after its last entry"

# --- What its layers hold, and whose they are (fourth review) ----------------------------------------------------------

# An entry is a file or a folder on the VPS whatever the tar weighs: each is charged a block of disk, and all the
# layers together hold no more than 32768 (the api's image: 4057).
refused layer-folders "its layers weigh more than 1 MiB once opened"
refused layer-entries "its layers hold more than 32768 entries" 1024
refused layers-entries "its layers hold more than 32768 entries" 1024
# Each layer is the one the config lists at its place, by the sha256 of its plain tar.
refused diff-other "the layer 'aa/layer.tar' is not the one the image config lists there"
refused diff-order "the layer 'aa/layer.tar' is not the one the image config lists there"
refused diff-none "the image config does not list the layers of manifest.json"

# --- What Docker says of an image it loaded -----------------------------------------------------------------------------

loaded() { # loaded <json>: accepted or refused
  local status=0
  python3 -I image.py loaded <<<"$1" >/dev/null 2>"$work/said" || status=$?
  case "$status" in 0) echo accepted ;; 3) echo refused ;; *) echo "status $status" ;; esac
}
check "loaded: no label" accepted "$(loaded '{"Cmd": ["bash"], "Labels": null, "Volumes": null, "OnBuild": null}')"
check "loaded: no config at all" accepted "$(loaded null)"
check "loaded: caddy's labels" accepted "$(loaded '{"Labels": {"org.opencontainers.image.vendor": "Light Code Labs"}}')"
check "loaded: a Traefik label" refused "$(loaded '{"Labels": {"traefik.enable": "true"}}')"
check "  says so" yes "$(says "the loaded image: label 'traefik.enable'")"
check "loaded: a volume" refused "$(loaded '{"Labels": {}, "Volumes": {"/srv": {}}}')"
check "loaded: not JSON" refused "$(loaded 'Error response from daemon')"
echo "all good"
