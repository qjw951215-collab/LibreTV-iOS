FROM node:22-alpine
WORKDIR /app
ENV NODE_ENV=production PORT=8080
COPY archive.mjs .
USER node
EXPOSE 8080
CMD ["node","archive.mjs"]
