# The Quickscope Jousting service (M25, docs/azure/ARCHITECTURE.md).
#
# Two stages: the SDK image restores (locked to service/**/packages.lock.json) and publishes; the
# runtime image is chiseled - no shell, no package manager, a non-root user - with "extra" for ICU,
# which SQL Server's client needs. Both pinned by digest, so a rebuild next month is the same base;
# bump them on purpose. Built from the repo root:
#
#   docker build -f deploy/service/Dockerfile -t qsj-service:0.26.1 .
#
# One image runs three ways: the web service (default), `--migrate` (a Container Apps Job, and a
# one-shot container on Compose) and `--janitor` (a scheduled Container Apps Job).
FROM mcr.microsoft.com/dotnet/sdk:10.0.404-noble-amd64@sha256:a82c44c2efe00953d66a37e90d307c4cfbd1e974b16e3b2a2fc665331946c9af AS build
ENV DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
WORKDIR /src
# Restore first, from the project files alone, so a code change does not re-download packages.
COPY service/global.json service/Directory.Build.props service/Directory.Packages.props ./
COPY service/src/Qsj.Service/Qsj.Service.csproj service/src/Qsj.Service/packages.lock.json src/Qsj.Service/
RUN dotnet restore src/Qsj.Service/Qsj.Service.csproj --locked-mode
COPY service/src/ src/
ARG VERSION=0.0.0
RUN dotnet publish src/Qsj.Service/Qsj.Service.csproj -c Release -o /out --no-restore \
	-p:Version=$VERSION -p:UseAppHost=false

FROM mcr.microsoft.com/dotnet/aspnet:10.0.15-noble-chiseled-extra-amd64@sha256:d7b46e22d4aa94202b11db3906f4fb053ec54d85833c6c7a9d4d2dde94d666d6
WORKDIR /app
COPY --from=build /out .
# The chiseled image's own non-root user (app, 1654).
USER $APP_UID
ENV ASPNETCORE_HTTP_PORTS=8080 DOTNET_CLI_TELEMETRY_OPTOUT=1
EXPOSE 8080
ENTRYPOINT ["dotnet", "Qsj.Service.dll"]
