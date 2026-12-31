class_name BuildInfo
extends RefCounted
## Wird von tools/build.sh bei jedem Build neu geschrieben. Nicht von Hand ändern.
const VERSION := "0.13.0"
const BUILD := 15
const DATE := "31.12.2026"
## Nur Geräte mit gleicher Netzversion können zusammen fahren.
const NET := 12
