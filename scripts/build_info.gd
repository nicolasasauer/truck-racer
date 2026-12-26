class_name BuildInfo
extends RefCounted
## Wird von tools/build.sh bei jedem Build neu geschrieben. Nicht von Hand ändern.
const VERSION := "0.7.0"
const BUILD := 8
const DATE := "26.12.2026"
## Nur Geräte mit gleicher Netzversion können zusammen fahren.
const NET := 8
