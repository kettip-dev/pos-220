FROM ghcr.io/cirruslabs/flutter:stable AS builder

WORKDIR /app
COPY pubspec.yaml analysis_options.yaml ./
COPY brands ./brands
COPY assets ./assets
COPY lib ./lib

# Generate platform runners (web + android + ios) cleanly inside the Linux container
RUN flutter create . --platforms=web,android,ios --org app.allkh.pos --project-name restropro_mobile_app
RUN flutter pub get
RUN flutter build web --release --dart-define-from-file=brands/local_web.json

FROM nginx:1.25-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=builder /app/build/web /usr/share/nginx/html
EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]
