import { util } from '@aws-appsync/utils';

export function onSubscribe(ctx) {
  if (!ctx.identity || !ctx.identity.sub || ctx.info.channel.path !== `/inbox/${ctx.identity.sub}`) {
    util.unauthorized();
  }
}
