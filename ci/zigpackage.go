package main

// Building a Zig package that depends on another package in this repo.
//
// The zig module mounts whatever directory it is handed at /src and runs there.
// That was enough while every package stood alone, but it is not enough for the
// first one that does not: arduino-due/blinky's build.zig.zon names
// `.hal = .{ .path = "../../lib/hal" }`, and with only the blinky mounted that
// path resolves to /lib/hal, which is not there. Issue #42 predicted exactly
// this ("a project reaching across the tree has to survive the Dagger zig
// module building it with --source=./arduino-due/blinky, which is a narrower
// source context than the repo root"), and it is plumbing every future project
// that consumes lib/ needs, so it lives here once rather than per gate.
//
// The fix is to hand zig the same layout a checkout has -- but only the parts
// of it the package can reach. zigPackage reads the package's build.zig.zon,
// follows every local `.path` dependency (and theirs, transitively), and mounts
// exactly those directories at their repo-relative places, with the working
// directory set to the package. Relative paths then resolve just as they do on
// a developer's disk, and nothing else in the repo is uploaded, so an unrelated
// edit does not invalidate a package's cached build.
//
// URL dependencies (`.url = ...`) are zig's own business and are left alone.

import (
	"context"
	"fmt"
	"path"
	"regexp"
	"sort"
	"strings"

	"dagger/ci/internal/dagger"
)

// repoMount is where the reconstructed slice of the repository is mounted. Not
// /src: the zig module keeps its own mount there, which is how it still infers
// the toolchain version from the package's own build.zig.zon.
const repoMount = "/repo"

// pathDepRE matches a local dependency's `.path = "..."` in a build.zig.zon.
// It cannot match the manifest's `.paths = .{ ... }` list: that key has an `s`
// between `path` and `=`, which `\s*` does not accept.
var pathDepRE = regexp.MustCompile(`\.path\s*=\s*"([^"]*)"`)

// zigPackage returns the zig toolchain container for the package at pkg inside
// root, with the package and every local path dependency it declares mounted
// where `zig build` will look for them, and the working directory set to the
// package. Run `zig build ...` in it exactly as you would in a checkout.
func zigPackage(ctx context.Context, root *dagger.Directory, pkg string) (*dagger.Container, error) {
	pkg, err := cleanPackagePath(pkg)
	if err != nil {
		return nil, err
	}
	dirs, err := localPackages(ctx, root, pkg)
	if err != nil {
		return nil, err
	}
	tree := dag.Directory()
	for _, dir := range dirs {
		tree = tree.WithDirectory(dir, root.Directory(dir))
	}
	return dag.Zig().Container(root.Directory(pkg)).
		WithMountedDirectory(repoMount, tree).
		WithWorkdir(repoMount + "/" + pkg), nil
}

// cleanPackagePath normalizes a package path and rejects one that does not name
// a directory strictly inside the repository root.
func cleanPackagePath(pkg string) (string, error) {
	cleaned := path.Clean(strings.TrimPrefix(pkg, "./"))
	if pkg == "" || cleaned == "." || path.IsAbs(cleaned) ||
		cleaned == ".." || strings.HasPrefix(cleaned, "../") {
		return "", fmt.Errorf(
			"package %q must be a path inside the repository root, e.g. arduino-due/blinky", pkg,
		)
	}
	return cleaned, nil
}

// localPackages returns pkg plus every package it reaches through local
// `.path` dependencies, transitively, as sorted repo-relative paths. A
// dependency that climbs out of the repository, or names a directory that does
// not exist, is an error naming the manifest that declared it.
func localPackages(ctx context.Context, root *dagger.Directory, pkg string) ([]string, error) {
	seen := map[string]bool{pkg: true}
	queue := []string{pkg}
	for len(queue) > 0 {
		current := queue[0]
		queue = queue[1:]

		manifest := current + "/build.zig.zon"
		ok, err := root.Exists(ctx, manifest)
		if err != nil {
			return nil, fmt.Errorf("looking for %s: %w", manifest, err)
		}
		if !ok {
			continue // a package with no manifest declares no dependencies
		}
		content, err := root.File(manifest).Contents(ctx)
		if err != nil {
			return nil, fmt.Errorf("reading %s: %w", manifest, err)
		}

		for _, rel := range localDependencyPaths(content) {
			dep := path.Join(current, rel)
			if dep == "." || dep == ".." || strings.HasPrefix(dep, "../") {
				return nil, fmt.Errorf(
					"%s: dependency path %q leaves the repository, so no build here can reach it",
					manifest, rel,
				)
			}
			if seen[dep] {
				continue
			}
			exists, err := root.Exists(ctx, dep, dagger.DirectoryExistsOpts{
				ExpectedType: dagger.ExistsTypeDirectoryType,
			})
			if err != nil {
				return nil, fmt.Errorf("looking for %s: %w", dep, err)
			}
			if !exists {
				return nil, fmt.Errorf(
					"%s: dependency path %q resolves to %s, which is not a directory in this repository",
					manifest, rel, dep,
				)
			}
			seen[dep] = true
			queue = append(queue, dep)
		}
	}

	dirs := make([]string, 0, len(seen))
	for dir := range seen {
		dirs = append(dirs, dir)
	}
	sort.Strings(dirs)
	return dirs, nil
}

// localDependencyPaths extracts every `.path = "..."` value from a
// build.zig.zon, ignoring `//` comments. The scan is textual, like the zig
// module's own reading of `minimum_zig_version`: ZON is this repo's own uniform
// idiom here, and the only shape a local dependency takes is one line naming
// its path.
func localDependencyPaths(zon string) []string {
	var paths []string
	for line := range strings.SplitSeq(zon, "\n") {
		if c := strings.Index(line, "//"); c >= 0 {
			line = line[:c]
		}
		for _, m := range pathDepRE.FindAllStringSubmatch(line, -1) {
			paths = append(paths, m[1])
		}
	}
	return paths
}

// Build runs `zig build` for one package of the repository and returns its
// `zig-out` install directory -- the compile gate for a project, and the build
// Artifacts renders from.
//
// It takes the repository root and the package's path inside it, rather than
// the package directory alone, so that a package depending on another one here
// (`.path = "../../lib/hal"`) builds: see zigPackage. For a package with no
// local dependencies it is the same `zig build` the zig module runs, through
// the same pinned toolchain.
func (m *Ci) Build(
	ctx context.Context,
	// The repository root. Build outputs are ignored to keep the uploaded
	// context small; only the package and what it depends on are mounted.
	// +ignore=[".git", "**/zig-out", "**/.zig-cache"]
	source *dagger.Directory,
	// The package to build: the directory holding its build.zig, relative to
	// source, e.g. "arduino-due/blinky".
	pkg string,
	// Optimize mode passed as -Doptimize=; empty leaves it to the package's
	// build.zig (the blinky defaults to ReleaseSmall).
	// +optional
	optimize string,
) (*dagger.Directory, error) {
	if source == nil {
		return nil, fmt.Errorf("source is required (the repository root)")
	}
	switch optimize {
	case "", "Debug", "ReleaseSafe", "ReleaseFast", "ReleaseSmall":
	default:
		return nil, fmt.Errorf(
			"invalid optimize %q: must be one of Debug, ReleaseSafe, ReleaseFast, ReleaseSmall",
			optimize,
		)
	}
	ctr, err := zigPackage(ctx, source, pkg)
	if err != nil {
		return nil, err
	}
	cmd := []string{"zig", "build"}
	if optimize != "" {
		cmd = append(cmd, "-Doptimize="+optimize)
	}
	return ctr.WithExec(cmd).Directory("zig-out"), nil
}
