class_name BuildInfo
extends RefCounted
## Wird von tools/build.sh bei jedem Build neu geschrieben. Nicht von Hand ändern.
const VERSION := "0.15.0"
const BUILD := 18
const DATE := "02.01.2027"
## Nur Geräte mit gleicher Netzversion können zusammen fahren.
const NET := 12
