class_name BuildInfo
extends RefCounted
## Wird von tools/build.sh bei jedem Build neu geschrieben. Nicht von Hand ändern.
const VERSION := "0.12.0"
const BUILD := 13
const DATE := "30.12.2026"
## Nur Geräte mit gleicher Netzversion können zusammen fahren.
const NET := 12
