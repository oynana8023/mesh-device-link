FROM node:20-slim

WORKDIR /app

COPY package.json ./
COPY src ./src

ENV PORT=8760
EXPOSE 8760

CMD ["node", "src/index.js"]
