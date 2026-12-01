# Unaru

Unaru is a command-line client for Zerodha's Kite Connect API.

## Language

**Kite Connect Application**:
A registration in the Kite Connect developer console with an API key, an API secret, and a redirect URL. The operator owns the application they use with Unaru.

**Kite Session**:
A signed-in relationship between a Zerodha user and a **Kite Connect Application**. Its **Access Token** expires or can be revoked.

**Request Token**:
A short-lived, single-use credential issued by Kite Connect after a user signs in. It can be exchanged for an **Access Token**.

**Access Token**:
A credential used with a **Kite Connect Application**'s API key to authenticate API requests for a **Kite Session**.

**Equity Holding**:
A delivery equity holding Kite reports for a Zerodha account. It can include shares held in demat and shares awaiting settlement.
