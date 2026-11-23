# Erreurs produites PAR NGINX, au format application/problem+json (RFC 9457).
# Les erreurs produites par les services traversent la gateway sans être modifiées
# (proxy_intercept_errors reste à off, valeur par défaut).
# Fichier inclus dans le bloc server ; extension .inc pour ne pas être chargé au niveau http.

error_page 400 @err400;
error_page 401 @err401;
error_page 404 @err404;
error_page 405 @err405;
error_page 413 @err413;
error_page 429 @err429;
error_page 502 @err502;
error_page 503 @err503;
error_page 504 @err504;

location @err400 {
    internal; default_type application/problem+json;
    include /etc/nginx/snippets/cors.conf;
    include /etc/nginx/snippets/security-headers.conf;
    return 400 '{"type":"about:blank","title":"Bad Request","status":400,"detail":"Requête invalide.","code":"REQUETE_INVALIDE","requestId":"$req_id"}';
}
location @err401 {
    internal; default_type application/problem+json;
    include /etc/nginx/snippets/cors.conf;
    include /etc/nginx/snippets/security-headers.conf;
    add_header WWW-Authenticate "Bearer" always;
    return 401 '{"type":"about:blank","title":"Unauthorized","status":401,"detail":"Authentification requise.","code":"AUTHENTIFICATION_REQUISE","requestId":"$req_id"}';
}
location @err404 {
    internal; default_type application/problem+json;
    include /etc/nginx/snippets/cors.conf;
    include /etc/nginx/snippets/security-headers.conf;
    return 404 '{"type":"about:blank","title":"Not Found","status":404,"detail":"Aucune route ne correspond à cette adresse.","code":"ROUTE_INCONNUE","requestId":"$req_id"}';
}
location @err405 {
    internal; default_type application/problem+json;
    include /etc/nginx/snippets/cors.conf;
    include /etc/nginx/snippets/security-headers.conf;
    add_header Allow "GET, HEAD, POST, PUT, OPTIONS" always;
    return 405 '{"type":"about:blank","title":"Method Not Allowed","status":405,"detail":"Méthode non autorisée par la gateway.","code":"METHODE_NON_AUTORISEE","requestId":"$req_id"}';
}
location @err413 {
    internal; default_type application/problem+json;
    include /etc/nginx/snippets/cors.conf;
    include /etc/nginx/snippets/security-headers.conf;
    return 413 '{"type":"about:blank","title":"Payload Too Large","status":413,"detail":"Corps de requête trop volumineux.","code":"CORPS_TROP_VOLUMINEUX","requestId":"$req_id"}';
}
location @err429 {
    internal; default_type application/problem+json;
    include /etc/nginx/snippets/cors.conf;
    include /etc/nginx/snippets/security-headers.conf;
    add_header Retry-After 1 always;
    return 429 '{"type":"about:blank","title":"Too Many Requests","status":429,"detail":"Trop de requêtes, réessayez dans un instant.","code":"TROP_DE_REQUETES","requestId":"$req_id"}';
}
location @err502 {
    internal; default_type application/problem+json;
    include /etc/nginx/snippets/cors.conf;
    include /etc/nginx/snippets/security-headers.conf;
    return 502 '{"type":"about:blank","title":"Bad Gateway","status":502,"detail":"Le service demandé est injoignable.","code":"SERVICE_AMONT_INDISPONIBLE","requestId":"$req_id"}';
}
location @err503 {
    internal; default_type application/problem+json;
    include /etc/nginx/snippets/cors.conf;
    include /etc/nginx/snippets/security-headers.conf;
    return 503 '{"type":"about:blank","title":"Service Unavailable","status":503,"detail":"Service momentanément indisponible.","code":"SERVICE_AMONT_INDISPONIBLE","requestId":"$req_id"}';
}
location @err504 {
    internal; default_type application/problem+json;
    include /etc/nginx/snippets/cors.conf;
    include /etc/nginx/snippets/security-headers.conf;
    return 504 '{"type":"about:blank","title":"Gateway Timeout","status":504,"detail":"Le service demandé n\'a pas répondu à temps.","code":"SERVICE_AMONT_DELAI_DEPASSE","requestId":"$req_id"}';
}
