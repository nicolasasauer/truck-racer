class_name BuildInfo
extends RefCounted
## Wird von tools/build.sh bei jedem Build neu geschrieben. Nicht von Hand ändern.
const VERSION := "0.10.0"
const BUILD := 11
const DATE := "28.12.2026"
## Nur Geräte mit gleicher Netzversion können zusammen fahren.
const NET := 10
