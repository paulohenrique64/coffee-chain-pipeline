# syntax=docker/dockerfile:1
# ---------- build: compila o React (Vite) ----------
FROM node:22-alpine AS build
WORKDIR /app

# URL da API embutida no bundle em tempo de build
ARG VITE_GATEWAY_API_URL
ENV VITE_GATEWAY_API_URL=$VITE_GATEWAY_API_URL

COPY package.json package-lock.json ./
RUN npm ci

COPY . .
RUN npm run build

# ---------- runtime: nginx sem root (porta 8080) ----------
FROM nginxinc/nginx-unprivileged:1.27-alpine
COPY --from=build /app/dist /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf
EXPOSE 8080
CMD ["nginx", "-g", "daemon off;"]
