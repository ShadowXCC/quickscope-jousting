# The Quickscope Jousting dedicated server (M24, docs/DESIGN.md "Online play").
#
# Built from an export, not from source: tools/server_image.sh runs tools/export.sh Server on this
# machine (the pinned Godot and its templates) and passes export/server/ as the build context, so the
# image never downloads Godot and is the same bytes the checks ran.
#
# The base is distroless (decided at Start M24): glibc, libgcc and libstdc++ and nothing else - no
# shell, no package manager - so the pull is small (most of an Azure Container Instances cold start
# is the pull) and there is little to patch. Debug a live one from its logs, or rebuild FROM the
# :debug-nonroot tag of the same image for a busybox shell. Pinned by digest, so a rebuild next month
# is the same base; bump it on purpose.
FROM gcr.io/distroless/cc-debian12:nonroot@sha256:9dac0a79194e45a7da0158a9c6da57b217585af0786db3845d1f0ec1a0dd182f

# Not root: the server needs no privilege, and listens above 1024.
WORKDIR /srv/qsj
COPY --chown=nonroot:nonroot qsj_server.x86_64 qsj_server.pck ./

# One match per container. ENet is UDP (Container Instances takes UDP; Container Apps does not).
EXPOSE 47910/udp

# The orders come from the environment: QSJ_ORDERS (JSON), and QSJ_TICKET_KEY and QSJ_REPORT_KEY
# as secure variables (scripts/online/server_orders.gd). Anything after the image name on
# `docker run` is appended to the server's own flags (the checks pass a debug link that way).
ENTRYPOINT ["/srv/qsj/qsj_server.x86_64", "--headless", "--", "--dedicated"]
