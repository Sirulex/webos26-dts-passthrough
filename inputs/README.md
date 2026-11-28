# Local LG G5 webOS 26 inputs

Store the following files in `inputs/webos26/`. Git ignores that directory.

| File | Source |
| --- | --- |
| `linux-6.12.44.tar.xz` | Upstream Linux 6.12.44 archive. See the [build guide](../docs/porting.md#prepare-the-build-tree) for its SHA-256. |
| `6.12.44.config` | Embedded config from firmware `43.21.96`. The reference config has SHA-256 `1100f12d709025fff35554081799d4eb92326bc2245133dce79c4d340ee80087`. |
| `earc_route-6.12.ko` | `webos25/restore/kmod-out/earc_route-6.12.ko` from upstream tag `webos25-2.86.7`. |
| `earc-route-load.sh` | `webos25/kmod/earc-route-load.sh` from the same tag. |

The upstream tag's directory names are part of the source paths for the two packaging inputs. `scripts/package.py` verifies both hashes before bundling the files into the local IPK. [Pinned upstream source and artifacts](https://github.com/josippapez/dts_restore_plus/tree/webos25-2.86.7/webos25)

Keep any raw `Image`, stock modules, and private logs here for offline analysis. The [investigation notes](../docs/investigation.md#target-and-decoder-state) record the reference image hash. Store credentials outside the repository.
