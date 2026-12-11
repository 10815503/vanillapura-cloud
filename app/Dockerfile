# VanillaPura container image: React front end + ASP.NET Core 10 API in one image.

# ---- Stage 1: build the React front end ---------------------------------------
FROM node:22-alpine AS web
WORKDIR /src/web
COPY web/package.json web/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY web/ ./
# vite.config.js writes the built files to ../api/wwwroot (/src/api/wwwroot)
RUN npm run build

# ---- Stage 2: restore, build and publish the API -----------------------------
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS api
WORKDIR /src/api
COPY api/VanillaPura.Api.csproj ./
RUN dotnet restore
COPY api/ ./
COPY --from=web /src/api/wwwroot ./wwwroot
RUN dotnet publish -c Release -o /out --no-restore

# ---- Stage 3: small runtime image, runs as a non-root user -------------------
FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=api /out ./
ENV ASPNETCORE_HTTP_PORTS=8080 \
    ASPNETCORE_ENVIRONMENT=Production
EXPOSE 8080
USER $APP_UID
ENTRYPOINT ["dotnet", "VanillaPura.Api.dll"]
