FROM postgres:17-alpine
RUN apk add --no-cache bash
WORKDIR /migration
COPY run.sh /migration/run.sh
RUN chmod +x /migration/run.sh
ENTRYPOINT ["/migration/run.sh"]
