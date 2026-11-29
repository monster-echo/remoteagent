FROM node:20-alpine
WORKDIR /opt/relay
COPY relay.js .
USER node
EXPOSE 8787
ENV PORT=8787
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:'+(process.env.PORT||8787)+'/agent/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
CMD ["node", "relay.js"]
