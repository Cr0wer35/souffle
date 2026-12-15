#!/usr/bin/env python3
# What a build job's image may say, checked on the VPS before and after `docker load`.
# Installed root-owned as /usr/local/sbin/souffle-deploy-image by install.sh, run by
# souffle-deploy-apply with `python3 -I`. See README.md, « What an image may say ».
#   archive <name> <tag> <image.tar>  checks image.tar, then writes on stdout the only
#                                     archive `docker load` is given
#   loaded                            checks, on stdin, what Docker says of the image it
#                                     loaded: `docker image inspect -f '{{json .Config}}'`
# The build jobs run code from npm and crates.io: image.tar is hostile until read.
# Checking it « as Docker reads it » failed twice: a second manifest under a name Docker
# normalises, a link Docker writes through, JSON keys that Go matches whatever their
# case. So Docker never reads it. `archive` reads image.tar on its own terms, without
# writing a file, then writes a new archive from scratch: one manifest of ours, the
# config and the layers, under names of ours. No name, link, index or tag chosen by the
# build reaches Docker. Exit 3: refused, the reason on stderr, in one line.
import hashlib
import io
import json
import os
import posixpath
import resource
import sys
import tarfile

# The label keys of the OCI image specification, which caddy:2 carries. Any other is
# refused: a container gets its image's labels, compose cannot take one away, and
# Traefik (traefik.*), Coolify (coolify.*) and others obey the labels they find.
OCI_KEYS = "authors base.digest base.name created description documentation licenses"
OCI_KEYS += " ref.name revision source title url vendor version"
LABELS = frozenset("org.opencontainers.image." + key for key in OCI_KEYS.split())
# A saved image holds a few dozen entries.
MEMBERS = 4096
LAYERS = 200
JSON_BYTES = 4 * 1024 * 1024
MEMORY = 512 * 1024 * 1024


class Refused(Exception):
    pass


def shown(text):
    """Something the archive says, safe on a public log: one line of ASCII, cut."""
    return ascii(text)[:120]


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


def read_image(image, want):
    """The config (bytes) and the layers (entries) of the one image named `want`."""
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
    return config, [blob(path) for path in layers]


def write_archive(out, image, want, config, layers):
    """A docker-archive of one image, named `want` and nothing else."""
    with tarfile.open(fileobj=out, mode="w|", format=tarfile.GNU_FORMAT) as loadable:

        def add(name, size, data):
            entry = tarfile.TarInfo(name)
            entry.size, entry.mode = size, 0o644
            loadable.addfile(entry, data)

        config_name = hashlib.sha256(config).hexdigest() + ".json"
        add(config_name, len(config), io.BytesIO(config))
        written, names = {}, []
        for member in layers:
            if member.offset not in written:
                written[member.offset] = "layer-%d.tar" % len(written)
                add(written[member.offset], member.size, image.extractfile(member))
            names.append(written[member.offset])
        described = {"Config": config_name, "RepoTags": [want], "Layers": names}
        manifest = json.dumps([described]).encode()
        add("manifest.json", len(manifest), io.BytesIO(manifest))


def main(arguments):
    if len(arguments) == 4 and arguments[0] == "archive":
        want = arguments[1] + ":" + arguments[2]
        # « r: »: a plain tar, never a compressed one.
        with tarfile.open(arguments[3], "r:") as image:
            config, layers = read_image(image, want)
            # Every check passed: only now is anything written.
            write_archive(sys.stdout.buffer, image, want, config, layers)
    elif arguments == ["loaded"]:
        check_settings(strict_json(sys.stdin.buffer.read(JSON_BYTES)))
    else:
        sys.exit(
            "usage: souffle-deploy-image archive <name> <tag> <image.tar> | loaded"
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
