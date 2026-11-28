FROM node:20-alpine
WORKDIR /opt/relay
COPY relay.js .
USER node
EXPOSE 8787
CMD ["node", "relay.js"]
