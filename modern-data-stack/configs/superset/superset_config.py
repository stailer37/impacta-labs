ENABLE_PROXY_FIX = True
SECRET_KEY = "This-is-NOT-Secure!"
PREVENT_UNSAFE_DB_CONNECTIONS = False
TALISMAN_ENABLED = False
# Superset e Airflow rodam no mesmo host (localhost), e o navegador não separa cookies por porta.
# Os dois usariam o cookie "session": entrar num derrubaria a sessão do outro. Um nome próprio evita isso.
SESSION_COOKIE_NAME = "superset_session"
