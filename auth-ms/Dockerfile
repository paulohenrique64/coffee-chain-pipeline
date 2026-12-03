FROM node:20.11.1-alpine

WORKDIR /app

COPY package*.json ./

RUN npm cache clean --force
RUN npm install --legacy-peer-deps
RUN npm i @types/passport --save
RUN npm i --save @nestjs/passport passport

COPY . .

# prisma.config.ts exige DATABASE_URL só para carregar a config; o generate não conecta no banco.
# A URL real é injetada em runtime (compose / K8s Secret / Nomad).
RUN DATABASE_URL=postgresql://build:build@localhost:5432/build npx prisma generate

RUN npm run build

EXPOSE 3333

CMD [  "npm", "run", "start:migrate:prod" ]