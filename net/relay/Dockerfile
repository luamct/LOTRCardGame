# The relay, run by the stock Godot binary on a project of two scripts: it needs none
# of the game. Built by `fly deploy` in this folder (see fly.toml).

FROM debian:bookworm-slim

ARG GODOT_VERSION=4.8-stable

RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates wget unzip libfontconfig1 \
	&& wget -q "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip" \
	&& unzip -q "Godot_v${GODOT_VERSION}_linux.x86_64.zip" \
	&& mv "Godot_v${GODOT_VERSION}_linux.x86_64" /usr/local/bin/godot \
	&& rm "Godot_v${GODOT_VERSION}_linux.x86_64.zip" \
	&& apt-get purge -y wget unzip && apt-get autoremove -y && rm -rf /var/lib/apt/lists/*

RUN useradd --create-home --shell /usr/sbin/nologin relay
WORKDIR /relay
RUN printf 'config_version=5\n[application]\nconfig/name="LOTR relay"\n' > project.godot
COPY relay_server.gd relay_main.gd net/relay/
RUN chown -R relay:relay /relay
USER relay

# fly.toml sets $PORT, which relay_main.gd reads
ENV PORT=8916
EXPOSE 8916
CMD ["godot", "--headless", "--path", "/relay", "-s", "net/relay/relay_main.gd"]
