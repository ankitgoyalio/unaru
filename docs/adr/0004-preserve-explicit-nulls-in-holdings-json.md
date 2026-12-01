# Preserve explicit nulls in Holdings JSON

Detailed Holdings JSON keeps the documented keys present even when Kite omits their values. Encode optional values directly so clients can rely on one shape and distinguish an unavailable value from a reported zero. The summary table, summary JSON, and detailed JSON share the seven summary fields.
