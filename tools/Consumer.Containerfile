# SPDX-License-Identifier: MIT
# Optional Linux release template for a caller-owned synthetic consumer copy.
FROM docker.io/barichello/godot-ci:4.5.1@sha256:ed732ef7d470463cbcfbcbdc721ad798fab5a576705bd76587ce824f2cb98e59 AS engine
FROM localhost/godot-radio-fx-checks:4.5.1-gut9.5.0-v1
COPY --from=engine /root/.local/share/godot/export_templates/4.5.1.stable/linux_release.x86_64 /opt/export_templates/4.5.1.stable/linux_release.x86_64
RUN printf '4.5.1.stable\n' > /opt/export_templates/4.5.1.stable/version.txt
