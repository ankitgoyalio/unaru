# Unaru

Unaru is a command-line client for Zerodha's Kite Connect API.

## Language

**Kite Connect Application**:
A registration in the Kite Connect developer console with an API key, an API secret, and a redirect URL. The operator owns the application they use with Unaru.

**Kite Session**:
A signed-in relationship between a Zerodha user and a **Kite Connect Application**. Its **Access Token** expires or can be revoked.

**Request Token**:
A short-lived, single-use credential issued by Kite Connect after a user signs in. It can be exchanged for an **Access Token**.

**Kite Callback URL**:
The URL Kite sends the browser to after sign-in. It contains the **Request Token** for the sign-in attempt and uses the **Kite Connect Application**'s registered redirect URL.

**Access Token**:
A credential used with a **Kite Connect Application**'s API key to authenticate API requests for a **Kite Session**.

**Equity Holding**:
A delivery equity holding Kite reports for a Zerodha account. It can include shares held in demat and shares awaiting settlement.

**Net Position**:
The net exposure Kite reports for an instrument on an exchange and under a trading product. A **Net Position** can have zero quantity and still carry profit or loss.

**Available Funds**:
The net balance Kite reports as available for trading in a segment.

**Used Margin**:
The total margin Kite reports as utilised in a trading segment.

**Order**:
An instruction to buy or sell an instrument. Kite reports its status and how much of the requested quantity has filled.
