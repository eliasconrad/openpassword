# Security score

OpenPassword computes the security score on your Mac. The formula is public, so you can check it.

## Points per secret

Every item with a stored secret (password, API key, and so on) earns 0 to 100 points.

| Fact | Effect |
|---|---|
| Strength strong / good / fair / weak / empty | 100 / 80 / 55 / 20 / 0 |
| Found in a known data breach (opt-in check) | 0, whatever the strength |
| Same secret used in another item | points x 0.5 |
| A website address uses `http://` | -20 |
| Password not changed for more than a year | -10 |
| Login on a site that offers one-time codes, with none set up | -10 |

Points stay between 0 and 100.

## Vault score

The vault score is the average of all secrets, rounded. A vault with no secrets scores 100. A score of 100 means that no secret has a problem: if any secret loses points, the score is at most 99.

| Score | Band |
|---|---|
| 0-39 | Poor |
| 40-59 | Fair |
| 60-79 | Good |
| 80-89 | Very good |
| 90-100 | Excellent |

## Two-factor authentication

OpenPassword ships the 2fa.directory list (MIT, about 2,450 domains) in `Web/assets/twofactor.json`. A login counts as missing 2FA only when one of its URLs belongs to a site on that list that offers one-time codes (TOTP), and the item has no one-time code. Sites without 2FA, or with only SMS or security keys, are never flagged. Lookups are local. Refresh the list with `Scripts/update_2fa_directory.py`.

Source: `SecurityScore` in `Sources/OpenPassword/Models.swift`.
