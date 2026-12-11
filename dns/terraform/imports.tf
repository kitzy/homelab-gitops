# State moved from HCP Terraform to R2 in December 2026 (HCSEC-2026-64): rather
# than carry over state from the breached service, the new state was rebuilt by
# importing the live zones and records. The IDs below were generated from the
# Cloudflare API by matching each for_each key's name, type and content.
# Once the first apply has run, these blocks are no-ops and this file can be
# deleted. Don't edit zone files between generating it and that apply: a new
# record has no ID here and is simply created, but a changed one would no
# longer match its import.

locals {
  import_cloudflare_zone_ids = {
    "ixatra.com"       = "78d9ba431c8abd08817dc0b580ccf5d5"
    "kitzmiller.me"    = "2bfadc381c4d67c680d64dc85f2839b1"
    "kitzy.com"        = "c5889e7fdf125f880a4b8b7ed73853e5"
    "kitzy.me"         = "60a863618664218cc5f870f3f13c4cb1"
    "kitzy.net"        = "93b6fe5ede0b93f103e7e01431decc90"
    "kitzy.org"        = "aed30e601f309f77dd1367ac18589f6d"
    "leftofthedial.fm" = "c38a2c0b5db8614cb5cd74b5afe1c1fc"
  }

  # "<zone id>/<record id>"
  import_cloudflare_record_ids = {
    "ixatra.com_*_CNAME_0"                          = "78d9ba431c8abd08817dc0b580ccf5d5/a13f196a4ac38a64b59c4494bebf57b7"
    "ixatra.com_ixatra.com_CNAME_0"                 = "78d9ba431c8abd08817dc0b580ccf5d5/457bb700180400a2ee51930004aed86f"
    "ixatra.com_ixatra.com_MX_0"                    = "78d9ba431c8abd08817dc0b580ccf5d5/6f23a5f952f9b1a14783d07fee7a498e"
    "kitzmiller.me_*_CNAME_0"                       = "2bfadc381c4d67c680d64dc85f2839b1/9f306a72239b6d97d39121e8304035cf"
    "kitzmiller.me_google._domainkey_TXT_0"         = "2bfadc381c4d67c680d64dc85f2839b1/2798eaed307c16e131f86fcd1e39c897"
    "kitzmiller.me_kitzmiller.me_CNAME_0"           = "2bfadc381c4d67c680d64dc85f2839b1/25e94fbcad7a33ecbfe0c69131a75510"
    "kitzmiller.me_kitzmiller.me_MX_0"              = "2bfadc381c4d67c680d64dc85f2839b1/99756fb28b0f92d9010cabca8f97e06b"
    "kitzmiller.me_kitzmiller.me_MX_1"              = "2bfadc381c4d67c680d64dc85f2839b1/85fc06065220258f935ea7d462429c44"
    "kitzmiller.me_kitzmiller.me_MX_2"              = "2bfadc381c4d67c680d64dc85f2839b1/c9e65cdf9a8be1859fadcfdbaccc6d69"
    "kitzmiller.me_kitzmiller.me_MX_3"              = "2bfadc381c4d67c680d64dc85f2839b1/edcd1182dbc14ff866c40e025295289e"
    "kitzmiller.me_kitzmiller.me_MX_4"              = "2bfadc381c4d67c680d64dc85f2839b1/5e6ec138905ee2a05da8806e8bf3dc32"
    "kitzmiller.me_kitzmiller.me_TXT_0"             = "2bfadc381c4d67c680d64dc85f2839b1/edb20ba0d7e6b28fa1379575493c9c12"
    "kitzmiller.me_kitzmiller.me_TXT_1"             = "2bfadc381c4d67c680d64dc85f2839b1/a44fb398a71790f0e4ec77d579f93e68"
    "kitzy.com_*_CNAME_0"                           = "c5889e7fdf125f880a4b8b7ed73853e5/cd2788a2fb2a28894f5d75f539e398a0"
    "kitzy.com__atproto_TXT_0"                      = "c5889e7fdf125f880a4b8b7ed73853e5/aed4cb947c482f7e83a828842111c6d6"
    "kitzy.com__dmarc_TXT_0"                        = "c5889e7fdf125f880a4b8b7ed73853e5/dd1d0e446539798b4252a052011d64d2"
    "kitzy.com__github-pages-challenge-kitzy_TXT_0" = "c5889e7fdf125f880a4b8b7ed73853e5/ab342f298143a3f39139eaf536de5923"
    "kitzy.com_google._domainkey_TXT_0"             = "c5889e7fdf125f880a4b8b7ed73853e5/17383faa7db71d254f26f44f61a36689"
    "kitzy.com_kitzy.com_AAAA_0"                    = "c5889e7fdf125f880a4b8b7ed73853e5/4e396ebcb9856a9d09d1e3ad7cb473a7"
    "kitzy.com_kitzy.com_AAAA_1"                    = "c5889e7fdf125f880a4b8b7ed73853e5/2b31362e08d6914d8fa4be501bff5ca9"
    "kitzy.com_kitzy.com_AAAA_2"                    = "c5889e7fdf125f880a4b8b7ed73853e5/0db87718fdd488db40936de384d52000"
    "kitzy.com_kitzy.com_AAAA_3"                    = "c5889e7fdf125f880a4b8b7ed73853e5/4c31326b730e467e5db07f488350a84f"
    "kitzy.com_kitzy.com_A_0"                       = "c5889e7fdf125f880a4b8b7ed73853e5/f90ee850396077900d4b21d9cdb68319"
    "kitzy.com_kitzy.com_A_1"                       = "c5889e7fdf125f880a4b8b7ed73853e5/a5d29885da3fd8e9f5cba5f1ac89d028"
    "kitzy.com_kitzy.com_A_2"                       = "c5889e7fdf125f880a4b8b7ed73853e5/f280600698190b6fb9758dd914870551"
    "kitzy.com_kitzy.com_A_3"                       = "c5889e7fdf125f880a4b8b7ed73853e5/b4d6fa39097c0918ebb65856ba93c6ee"
    "kitzy.com_kitzy.com_MX_0"                      = "c5889e7fdf125f880a4b8b7ed73853e5/d7995d2e94e237c34e51f74eac9a6de2"
    "kitzy.com_kitzy.com_MX_1"                      = "c5889e7fdf125f880a4b8b7ed73853e5/1e594a24d9bc706839fb3448ecc11f6f"
    "kitzy.com_kitzy.com_MX_2"                      = "c5889e7fdf125f880a4b8b7ed73853e5/4d138129440e271fa5f798382ed6ae99"
    "kitzy.com_kitzy.com_MX_3"                      = "c5889e7fdf125f880a4b8b7ed73853e5/55514d3060ab8957fe85a97b65fa3114"
    "kitzy.com_kitzy.com_MX_4"                      = "c5889e7fdf125f880a4b8b7ed73853e5/ef41a15bfbd874086f576f275a2b6750"
    "kitzy.com_kitzy.com_TXT_0"                     = "c5889e7fdf125f880a4b8b7ed73853e5/4e3acd18b38d111f7a4b91f2ff034626"
    "kitzy.com_kitzy.com_TXT_1"                     = "c5889e7fdf125f880a4b8b7ed73853e5/6fda04e6dbf4e6f78a40e0c5c097a989"
    "kitzy.com_kitzy.com_TXT_2"                     = "c5889e7fdf125f880a4b8b7ed73853e5/b4dc6d197900ff4c21f05012c48719e8"
    "kitzy.com_kitzy.com_TXT_3"                     = "c5889e7fdf125f880a4b8b7ed73853e5/ceef9a2ac4f68fc94aa9978e8e33a17e"
    "kitzy.com_kitzy.com_TXT_4"                     = "c5889e7fdf125f880a4b8b7ed73853e5/ce5af80c30b06230e9d6c9f885318b2f"
    "kitzy.com_kitzy.com_TXT_5"                     = "c5889e7fdf125f880a4b8b7ed73853e5/f9030f5c3621d3f216954f8efe501183"
    "kitzy.com_www_CNAME_0"                         = "c5889e7fdf125f880a4b8b7ed73853e5/70d3cecbb035fc419a9a098c75177a60"
    "kitzy.me_*_CNAME_0"                            = "60a863618664218cc5f870f3f13c4cb1/fa2961e96076f468400890c042bdb1cd"
    "kitzy.me_kitzy.me_CNAME_0"                     = "60a863618664218cc5f870f3f13c4cb1/d9e486107b48de6b4084ba73058b599e"
    "kitzy.me_kitzy.me_MX_0"                        = "60a863618664218cc5f870f3f13c4cb1/1ce71f6d3b613c901ef25d8c63e8d5e4"
    "kitzy.me_kitzy.me_MX_1"                        = "60a863618664218cc5f870f3f13c4cb1/31d71c0ab99ed5e2962e11c50a9d0c30"
    "kitzy.me_kitzy.me_MX_2"                        = "60a863618664218cc5f870f3f13c4cb1/2de35095617c2f8c42ebe9c5446b831f"
    "kitzy.me_kitzy.me_MX_3"                        = "60a863618664218cc5f870f3f13c4cb1/99af82569e37f752e387279e148a1167"
    "kitzy.me_kitzy.me_MX_4"                        = "60a863618664218cc5f870f3f13c4cb1/424f550f0e0db73902ef66ef3af16c0a"
    "kitzy.me_kitzy.me_TXT_0"                       = "60a863618664218cc5f870f3f13c4cb1/eb93577af34a152403b5a4006a272797"
    "kitzy.net_*_CNAME_0"                           = "93b6fe5ede0b93f103e7e01431decc90/3eda3a5536e068e0ea59c16e957fa95e"
    "kitzy.net_cctv_CNAME_0"                        = "93b6fe5ede0b93f103e7e01431decc90/950d24844b17380a2e9b20ce3f90dd71"
    "kitzy.net_drive_CNAME_0"                       = "93b6fe5ede0b93f103e7e01431decc90/4259babeb8955a4ed60f26df8d0619b9"
    "kitzy.net_files_CNAME_0"                       = "93b6fe5ede0b93f103e7e01431decc90/f9f201658fc82a1e4756685e9a42c409"
    "kitzy.net_fleet_CNAME_0"                       = "93b6fe5ede0b93f103e7e01431decc90/9435d4bae9fda185b6bb6bd2d10f6bab"
    "kitzy.net_gateway_A_0"                         = "93b6fe5ede0b93f103e7e01431decc90/95c79382afe2001456f4d24fed760d26"
    "kitzy.net_kitzy.net_CNAME_0"                   = "93b6fe5ede0b93f103e7e01431decc90/72e86c3678052fc26a2674ea85e55e7a"
    "kitzy.net_kitzy.net_MX_0"                      = "93b6fe5ede0b93f103e7e01431decc90/27b2a18e8316467d9b0850920a2c1fa1"
    "kitzy.net_kitzy.net_TXT_0"                     = "93b6fe5ede0b93f103e7e01431decc90/4f9085ee8bd15cd7de9523988703fe81"
    "kitzy.net_kitzy.net_TXT_1"                     = "93b6fe5ede0b93f103e7e01431decc90/b64c804e05927a8171a16e3dc3f80b72"
    "kitzy.net_kitzy.net_TXT_2"                     = "93b6fe5ede0b93f103e7e01431decc90/f92207041b6221a0c920c51b6e3782e7"
    "kitzy.net_nas_A_0"                             = "93b6fe5ede0b93f103e7e01431decc90/413712eb5337ac233b088a04dde58ece"
    "kitzy.net_status_CNAME_0"                      = "93b6fe5ede0b93f103e7e01431decc90/70dfe6899e3f1eb89060411173f77d43"
    "kitzy.org_*_CNAME_0"                           = "aed30e601f309f77dd1367ac18589f6d/3068bbb8008cd92f463980ca94f9d96b"
    "kitzy.org_kitzy.org_CNAME_0"                   = "aed30e601f309f77dd1367ac18589f6d/08446e502d393948b23d2bebe4033f3c"
    "kitzy.org_kitzy.org_MX_0"                      = "aed30e601f309f77dd1367ac18589f6d/85dd3f52176faa010bc1a3efe28d51d8"
    "kitzy.org_kitzy.org_MX_1"                      = "aed30e601f309f77dd1367ac18589f6d/a5995f83eb198dbb3a1a9430467ad4ba"
    "kitzy.org_kitzy.org_MX_2"                      = "aed30e601f309f77dd1367ac18589f6d/7767a9836dba04260044f78f4dacb7d4"
    "kitzy.org_kitzy.org_MX_3"                      = "aed30e601f309f77dd1367ac18589f6d/15cba2ed4c700143ecaa712f85faa2f6"
    "kitzy.org_kitzy.org_MX_4"                      = "aed30e601f309f77dd1367ac18589f6d/9668c438728171204f5a9e7ab3f95e65"
    "kitzy.org_kitzy.org_TXT_0"                     = "aed30e601f309f77dd1367ac18589f6d/31641d6038e3d3a86675542909c8e089"
    "kitzy.org_kitzy.org_TXT_1"                     = "aed30e601f309f77dd1367ac18589f6d/8e16c58f6804759e50e29b6d77e5b198"
    "leftofthedial.fm_*_CNAME_0"                    = "c38a2c0b5db8614cb5cd74b5afe1c1fc/01ee5b4e8a7ce840e8b17bb5e5e46341"
    "leftofthedial.fm__atproto_TXT_0"               = "c38a2c0b5db8614cb5cd74b5afe1c1fc/b418e1ea2d0c8adf6d5116b3a2aaa404"
    "leftofthedial.fm__dmarc_TXT_0"                 = "c38a2c0b5db8614cb5cd74b5afe1c1fc/488d13ab63a92023f1d43bc6d6c02553"
    "leftofthedial.fm_google._domainkey_TXT_0"      = "c38a2c0b5db8614cb5cd74b5afe1c1fc/89d58846dee9b3513b171b37aaaea1b5"
    "leftofthedial.fm_k2._domainkey_CNAME_0"        = "c38a2c0b5db8614cb5cd74b5afe1c1fc/750b0786cff9b493c737b9fc2185230f"
    "leftofthedial.fm_k3._domainkey_CNAME_0"        = "c38a2c0b5db8614cb5cd74b5afe1c1fc/407db33d99f1a3dfb1d7d5a1b974f18a"
    "leftofthedial.fm_leftofthedial.fm_CNAME_0"     = "c38a2c0b5db8614cb5cd74b5afe1c1fc/0db9f9870cdbc8962e131eef7cb51268"
    "leftofthedial.fm_leftofthedial.fm_MX_0"        = "c38a2c0b5db8614cb5cd74b5afe1c1fc/0eebd11945ecfa5297d822b946f8bbb1"
    "leftofthedial.fm_leftofthedial.fm_MX_1"        = "c38a2c0b5db8614cb5cd74b5afe1c1fc/10c121c799643790724d3bbb6957c9a8"
    "leftofthedial.fm_leftofthedial.fm_MX_2"        = "c38a2c0b5db8614cb5cd74b5afe1c1fc/2504f9ec6990ed563077ded64f4ad955"
    "leftofthedial.fm_leftofthedial.fm_MX_3"        = "c38a2c0b5db8614cb5cd74b5afe1c1fc/dcc2a4c902eeff74eb8ec93938b03406"
    "leftofthedial.fm_leftofthedial.fm_MX_4"        = "c38a2c0b5db8614cb5cd74b5afe1c1fc/e8dbf971270e0d12ffd2d70e27e3b6ff"
    "leftofthedial.fm_leftofthedial.fm_TXT_0"       = "c38a2c0b5db8614cb5cd74b5afe1c1fc/6b26c350918006fa59b0f2d5cfa57f88"
    "leftofthedial.fm_leftofthedial.fm_TXT_1"       = "c38a2c0b5db8614cb5cd74b5afe1c1fc/aac7a43a733a9c5637bcc6def4a3d512"
    "leftofthedial.fm_podcast_A_0"                  = "c38a2c0b5db8614cb5cd74b5afe1c1fc/be7c1b6d7c20c352ccc76b8d0ddd491e"
  }

  # Route 53 Domains: the import ID is the domain name.
  import_registered_domains = {
    "ixatra.com"    = "ixatra.com"
    "kitzmiller.me" = "kitzmiller.me"
    "kitzy.me"      = "kitzy.me"
    "kitzy.net"     = "kitzy.net"
    "kitzy.org"     = "kitzy.org"
  }
}

import {
  for_each = local.import_cloudflare_zone_ids
  to       = cloudflare_zone.this[each.key]
  id       = each.value
}

import {
  for_each = local.import_cloudflare_record_ids
  to       = cloudflare_dns_record.this[each.key]
  id       = each.value
}

import {
  for_each = local.import_registered_domains
  to       = aws_route53domains_registered_domain.this[each.key]
  id       = each.value
}
