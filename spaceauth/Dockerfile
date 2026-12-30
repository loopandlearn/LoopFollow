# Ruby 4.1 is what's known to work locally with this project's bundler/fastlane.
ARG RUBY_TAG=3.4
FROM ruby:${RUBY_TAG}-slim

# fastlane pulls in a few gems with C extensions (e.g. unf_ext), so build tools
# are needed. Only the fastlane gem is required for `spaceauth`.
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && gem install fastlane -v 2.240.1 --no-document

WORKDIR /out

COPY run.sh /usr/local/bin/run-spaceauth
RUN chmod +x /usr/local/bin/run-spaceauth

ENTRYPOINT ["/usr/local/bin/run-spaceauth"]
