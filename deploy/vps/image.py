#!/usr/bin/env python3
# What a build job's image may say, checked on the VPS before and after `docker load`.
# Installed root-owned as /usr/local/sbin/souffle-deploy-image by install.sh, run by
# souffle-deploy-apply with `python3 -I`. See README.md, « What an image may say ».
#   archive <name> <tag> <image.tar> <MiB>  checks image.tar, whose layers may weigh
#                                     that much once opened, then writes on stdout the
#                                     only archive `docker load` is given
#   loaded                            checks, on stdin, what Docker says of the image it
#                                     loaded: `docker image inspect -f '{{json .Config}}'`
# The build jobs run code from npm and crates.io: image.tar is hostile until read.
# Checking it « as Docker reads it » failed twice: a second manifest under a name Docker
# normalises, a link Docker writes through, JSON keys that Go matches whatever their
# case. So Docker never reads it. `archive` reads image.tar on its own terms, then
# writes a new archive from scratch: one manifest of ours, the config and the layers,
# under names of ours. No name, link, index or tag chosen by the build reaches Docker.
# Nor does a layer as the build packed it: a compressed one is opened here, up to the
# weight allowed, into a file beside image.tar (the only thing written, gone at the
# end); each is read as a plain tar, and Docker gets that tar inside a gzip of ours.
# Exit 3: refused, the reason on stderr, in one line.
import collections
import gzip
import hashlib
import io
import json
import os
import posixpath
import re
import resource
import struct
import sys
import tarfile
import tempfile
import zlib

# The label keys of the OCI image specification, which caddy:2 carries. Any other is
# refused: a container gets its image's labels, compose cannot take one away, and
# Traefik (traefik.*), Coolify (coolify.*) and others obey the labels they find.
OCI_KEYS = "authors base.digest base.name created description documentation licenses"
OCI_KEYS += " ref.name revision source title url vendor version"
LABELS = frozenset("org.opencontainers.image." + key for key in OCI_KEYS.split())
# A saved image holds a few dozen entries.
MEMBERS = 4096
LAYERS = 200
# The layers of the api's image hold 4057 entries (measured on 2026-12-15). Each
# becomes a file or a folder on the VPS, whatever it weighs in the tar: 60 000 empty
# folders are 30 MB of tar. So they are counted, over all the layers, and each is
# charged a block of disk against the weight allowed.
ENTRIES = 32768
ENTRY_BYTES = 4096
JSON_BYTES = 4 * 1024 * 1024
MEMORY = 512 * 1024 * 1024
# The most one deflate block holds when it is stored as it is.
STORED_BLOCK = 65535
MIB = 1024 * 1024


class Refused(Exception):
    pass


# GitHub's runner obeys « ##[command] » wherever it stands in a line, and « ::command:: »
# at its start: what the archive says is shown in characters that write neither.
UNSAFE = re.compile(r"[^A-Za-z0-9._/@+=, :-]")


def shown(text):
    """Something the archive says, safe on a public log: plain characters, cut."""
    return "'%s'" % UNSAFE.sub("?", str(text))[:120]


def strict_json(data):
    """JSON that has one reading only.

    Go, so Docker, matches the keys of an object whatever their case, and merges an
    object given twice: a key there twice, or in two cases, is refused.
    """

    def pairs(items):
        folded = [key.casefold() for key, _ in items]
        if len(set(folded)) != len(folded):
            raise Refused("a JSON key is there twice, or in two cases")
        return dict(items)

    def constant(name):
        raise Refused("not JSON: " + name)

    text = data.decode("utf-8")
    return json.loads(text, object_pairs_hook=pairs, parse_constant=constant)


def field(described, name):
    """The value Go reads for that key, whatever its case."""
    for key, value in described.items():
        if key.casefold() == name.casefold():
            return value
    return None


def check_settings(settings):
    """Refuses the settings of an image that reach beyond its container."""
    if settings is None:
        return
    if not isinstance(settings, dict):
        raise Refused("its config is not an object")
    labels = field(settings, "Labels")
    if labels is not None and not isinstance(labels, dict):
        raise Refused("its labels are not an object")
    for key in labels or {}:
        if key not in LABELS:
            allowed = "only those of org.opencontainers.image may be set"
            raise Refused("label %s: %s" % (shown(key), allowed))
    if field(settings, "Volumes"):
        raise Refused("it declares volumes, which outlive the container")
    if field(settings, "OnBuild"):
        raise Refused("it carries ONBUILD instructions")


def read_names(image):
    """Every entry by its normalised name: the plain files, and the links."""
    files, links, seen = {}, {}, set()
    for count, member in enumerate(image):
        if count >= MEMBERS:
            raise Refused("more than %d entries" % MEMBERS)
        if member.name.startswith("/") or ".." in member.name.split("/"):
            raise Refused(shown(member.name) + " is absolute or goes up")
        if member.size < 0:
            raise Refused(shown(member.name) + " says a negative size")
        short = posixpath.normpath(member.name)
        if short in seen:
            raise Refused(shown(member.name) + " is there twice")
        seen.add(short)
        plain = member.type in (tarfile.REGTYPE, tarfile.AREGTYPE)
        if plain and member.sparse is None:
            files[short] = member
        elif member.issym() or member.islnk():
            links[short] = member
        elif not member.isdir():
            raise Refused(shown(member.name) + " is no file, folder nor link")
    # `docker save` once wrote links, so one may be there. Nothing may be named through
    # one: « x -> . » then « x/manifest.json » is manifest.json for whoever extracts.
    for short in seen:
        parent = posixpath.dirname(short)
        while parent:
            if parent in links:
                through = (shown(short), shown(parent))
                raise Refused("%s is named through the link %s" % through)
            parent = posixpath.dirname(parent)
    return files, links


def read_json(image, member):
    if member.size > JSON_BYTES:
        raise Refused(shown(member.name) + " is too large")
    return image.extractfile(member).read()


# One layer as the plain tar Docker will extract: a file to read, and its size.
Layer = collections.namedtuple("Layer", "plain size")


def pieces(plain):
    """What is left to read of a file, a mebibyte at a time."""
    return iter(lambda: plain.read(MIB), b"")


def open_layer(image, member, room):
    """The layer `member` as a plain tar, of `room` bytes at most.

    `docker save` writes a layer plain or as a gzip, depending on where Docker keeps
    its images, and a gzip of a few kilobytes can hold gigabytes: it is opened here,
    into a file beside image.tar, and stopped once it weighs more than `room`.
    """
    packed = image.extractfile(member)
    if packed.read(2) != b"\x1f\x8b":
        return Layer(packed, member.size)
    packed.seek(0)
    plain, size = tempfile.TemporaryFile(dir=os.path.dirname(image.name)), 0
    with gzip.GzipFile(fileobj=packed) as opened:
        for piece in pieces(opened):
            size += len(piece)
            if size > room:
                break
            plain.write(piece)
    return Layer(plain, size)


def few_enough(entries):
    if entries > ENTRIES:
        raise Refused("its layers hold more than %d entries" % ENTRIES)


def check_layer(name, layer):
    """Refuses a layer that Docker would not write as it weighs; how many entries.

    A plain tar, and nothing else: Docker would also open a compressed one. No sparse
    file, which is written at the size it says; refused by what announces one, read or
    not, since Docker reads « GNU.sparse » records that tarfile does not.
    """
    layer.plain.seek(0)
    count = 0
    try:
        with tarfile.open(fileobj=layer.plain, mode="r:") as entries:
            for entry in iter(entries.next, None):
                entries.members.clear()  # tarfile keeps every entry it has read
                count += 1
                few_enough(count)
                if entry.size < 0:
                    raise Refused("the layer %s holds an entry of negative size" % name)
                records = any(key.startswith("GNU.sparse.") for key in entry.pax_headers)
                if entry.sparse is not None or records:
                    raise Refused("the layer %s holds a sparse file" % name)
            end = entries.offset
    except tarfile.TarError:
        raise Refused("the layer %s is no tar, plain or in a gzip" % name) from None
    # tarfile stops without a word at a header it cannot read. After the last entry
    # comes the end of a tar, which is zeros, or this was not one tar.
    layer.plain.seek(end)
    for piece in pieces(layer.plain):
        if piece.strip(b"\0"):
            raise Refused("the layer %s goes on after its last entry" % name)
    return count


def diff_id(layer):
    """The name the image config gives a layer: the sha256 of its plain tar."""
    layer.plain.seek(0)
    digest = hashlib.sha256()
    for piece in pieces(layer.plain):
        digest.update(piece)
    return "sha256:" + digest.hexdigest()


def read_layers(image, members, diff_ids, room):
    """The layers `members` name, as listed, each opened and checked once.

    `room` is what they may weigh together once opened, in bytes, each entry counted
    for a block of disk. Docker extracts a layer each time it is listed: listed twice,
    it weighs twice. `diff_ids` is what the config says each is, in the same order:
    Docker may take a layer it already has by that name, without reading the one sent.
    """
    listed, opened, checked, weight, entries = [], {}, {}, 0, 0

    def charge(amount):
        nonlocal weight
        weight += amount
        if weight > room:
            heavy = "its layers weigh more than %d MiB once opened (%d bytes an entry)"
            raise Refused(heavy % (room // MIB, ENTRY_BYTES))

    for member, said in zip(members, diff_ids):
        name, at = shown(member.name), member.offset
        if at not in opened:
            opened[at] = open_layer(image, member, room - weight)
        layer = opened[at]
        charge(layer.size)
        if at not in checked:
            checked[at] = check_layer(name, layer), diff_id(layer)
        count, digest = checked[at]
        entries += count
        few_enough(entries)
        charge(count * ENTRY_BYTES)
        if said != digest:
            other = "the layer %s is not the one the image config lists there"
            raise Refused(other % name)
        listed.append(layer)
    return listed


def read_image(image, want, room):
    """The config (bytes) and the layers of the one image named `want`.

    `room` is what its layers may weigh together once opened, in bytes.
    """
    files, links = read_names(image)

    def blob(path):
        """The plain file a manifest names, through one link at most."""
        if not isinstance(path, str) or path.startswith("/"):
            raise Refused("the manifest names %s" % shown(path))
        if ".." in path.split("/"):
            raise Refused("the manifest names %s" % shown(path))
        short = posixpath.normpath(path)
        link = links.get(short)
        if link is not None and link.islnk():
            short = posixpath.normpath(link.linkname)
        elif link is not None:
            beside = posixpath.dirname(short)
            short = posixpath.normpath(posixpath.join(beside, link.linkname))
        if short not in files:
            raise Refused("the manifest names %s, not a file here" % shown(path))
        return files[short]

    if "manifest.json" not in files:
        raise Refused("no manifest.json")
    entries = strict_json(read_json(image, files["manifest.json"]))
    if not isinstance(entries, list) or len(entries) != 1:
        raise Refused("manifest.json does not describe one image")
    entry = entries[0]
    if not isinstance(entry, dict):
        raise Refused("manifest.json does not describe one image")
    tags, layers = entry.get("RepoTags"), entry.get("Layers")
    if tags != [want]:
        raise Refused("the image is named %s, not %s" % (shown(tags), want))
    if not isinstance(layers, list) or len(layers) > LAYERS:
        raise Refused("manifest.json does not list its layers")
    config = read_json(image, blob(entry.get("Config")))
    described = strict_json(config)
    if not isinstance(described, dict):
        raise Refused("the image config is not an object")
    # `config` is what a container gets; `container_config`, which older builders
    # wrote beside it, is held to the same rule.
    check_settings(field(described, "config"))
    check_settings(field(described, "container_config"))
    rootfs = field(described, "rootfs")
    diff_ids = field(rootfs, "diff_ids") if isinstance(rootfs, dict) else None
    if not isinstance(diff_ids, list) or len(diff_ids) != len(layers):
        raise Refused("the image config does not list the layers of manifest.json")
    members = [blob(path) for path in layers]
    return config, read_layers(image, members, diff_ids, room)


class Stored:
    """A gzip of `size` bytes of `plain`, kept as they are, read as a file.

    Docker looks at the first bytes of a layer to tell whether it is compressed, and a
    file can be a tar for us and a gzip or a zstd for Docker. So it is given each
    layer inside this gzip, which it opens once: what it then reads as a tar is the
    tar that was read here. Nothing is compressed, so its length is known before a
    byte is read, which a tar entry needs.
    """

    def __init__(self, plain, size):
        blocks = max(1, -(-size // STORED_BLOCK))
        self.size = 18 + size + 5 * blocks
        self.pieces, self.held = self.written(plain, size, blocks), b""

    @staticmethod
    def written(plain, size, blocks):
        yield b"\x1f\x8b\x08\x00\x00\x00\x00\x00\x00\xff"
        crc = 0
        for block in range(blocks):
            piece = plain.read(STORED_BLOCK)
            crc = zlib.crc32(piece, crc)
            last, length = block == blocks - 1, len(piece)
            yield struct.pack("<BHH", last, length, length ^ 0xFFFF) + piece
        yield struct.pack("<II", crc, size & 0xFFFFFFFF)

    def read(self, count):
        while len(self.held) < count:
            piece = next(self.pieces, None)
            if piece is None:
                break
            self.held += piece
        taken, self.held = self.held[:count], self.held[count:]
        return taken


def write_archive(out, want, config, layers):
    """A docker-archive of one image, named `want` and nothing else."""
    with tarfile.open(fileobj=out, mode="w|", format=tarfile.GNU_FORMAT) as loadable:

        def add(name, size, data):
            entry = tarfile.TarInfo(name)
            entry.size, entry.mode = size, 0o644
            loadable.addfile(entry, data)

        config_name = hashlib.sha256(config).hexdigest() + ".json"
        add(config_name, len(config), io.BytesIO(config))
        written, names = {}, []
        for layer in layers:
            if layer not in written:
                written[layer] = "layer-%d.tar.gz" % len(written)
                layer.plain.seek(0)
                stored = Stored(layer.plain, layer.size)
                add(written[layer], stored.size, stored)
            names.append(written[layer])
        described = {"Config": config_name, "RepoTags": [want], "Layers": names}
        manifest = json.dumps([described]).encode()
        add("manifest.json", len(manifest), io.BytesIO(manifest))


def main(arguments):
    if len(arguments) == 5 and arguments[0] == "archive":
        want = arguments[1] + ":" + arguments[2]
        room = int(arguments[4]) * MIB
        # « r: »: a plain tar, never a compressed one.
        with tarfile.open(arguments[3], "r:") as image:
            config, layers = read_image(image, want, room)
            # Every check passed: only now is anything written.
            write_archive(sys.stdout.buffer, want, config, layers)
    elif arguments == ["loaded"]:
        check_settings(strict_json(sys.stdin.buffer.read(JSON_BYTES)))
    else:
        sys.exit(
            "usage: souffle-deploy-image archive <name> <tag> <image.tar> <MiB> | loaded"
        )


if __name__ == "__main__":
    what = "the loaded image" if sys.argv[1:] == ["loaded"] else "image.tar"
    try:
        # Reading takes a few megabytes; a header that asks for more is refused, not
        # served from the memory of a VPS that others share.
        resource.setrlimit(resource.RLIMIT_AS, (MEMORY, MEMORY))
    except (ValueError, OSError):
        pass
    try:
        main(sys.argv[1:])
        sys.stdout.flush()
    except Refused as why:
        print("%s: %s" % (what, why), file=sys.stderr)
        sys.exit(3)
    except BrokenPipeError:
        # docker load stopped reading, and said why.
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        sys.exit(1)
    except Exception as error:
        # A tar or a JSON that cannot be read. Its own words may be the build's.
        print("%s: unreadable (%s)" % (what, type(error).__name__), file=sys.stderr)
        sys.exit(3)
