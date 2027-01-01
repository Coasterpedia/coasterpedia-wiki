<template>
	<cdx-dialog
		class="rn-dialog"
		:open="isOpen"
		title="Rename"
		:subtitle="page"
		close-button-label="Close"
		:use-close-button="stage !== 'running'"
		:primary-action="primaryAction"
		:default-action="defaultAction"
		@primary="onPrimary"
		@default="onDefault"
		@update:open="onToggle"
	>
		<cdx-message v-if="fatal" type="error">{{ fatal }}</cdx-message>
		<p v-else-if="loading" class="rn-status">Reading {{ kind === 'park' || kind === 'manufacturer' ? 'the ' + words.head + '’s ' + words.members : 'the article' }}…</p>
		<template v-else>
			<!-- ── 1. the new names ─────────────────────────────────────── -->
			<template v-if="stage === 'names'">
				<p class="rn-intro">
					<template v-if="kind === 'manufacturer'">
						Correct the manufacturer’s name, the name of any product that’s wrong, or both.
						Each page moves to its right title and leaves a redirect, and its infobox and
						first line change to the right name. Categories named after the old titles move too.
					</template>
					<template v-else-if="kind === 'product'">
						Correct the product’s name, or only its title. The page moves and leaves a redirect,
						and its infobox and first line change to the right name. Its category moves too.
					</template>
					<template v-else-if="kind === 'park'">
						Type the park’s new name, the new name of each attraction that has one, or both.
						Leave the rest empty. Each page moves to its new title and leaves a redirect,
						and its infobox and first line {{ shared.correction ? 'change to the new name' : 'keep the old name' }}.
					</template>
					<template v-else>
						The page moves to its new title and leaves a redirect. The infobox and the
						first line {{ shared.correction ? 'change to the new name' : 'keep its old name' }}.
					</template>
				</p>

				<div v-if="parkRow" class="rn-group">
					<span class="rn-field__label">The {{ words.head }}</span>
					<ul class="rn-rows">
						<li class="rn-row">
							<div class="rn-row__old">{{ oldLabel( parkRow ) }}</div>
							<div class="rn-row__new">
								<p v-if="parkRow.blocked" class="rn-hint">{{ parkRow.blocked }}</p>
								<template v-else>
									<cdx-text-input
										v-model="parkRow.newName"
										:aria-label="'New name for ' + ( parkRow.name || parkRow.title )"
										placeholder="New name"
										:status="rowProblem( parkRow ) ? 'error' : 'default'"
									></cdx-text-input>
									<span v-if="rowProblem( parkRow )" class="rn-problem">{{ rowProblem( parkRow ) }}</span>
									<template v-if="showsTitle( parkRow )">
										<label v-if="parkRow.titleEdited" class="rn-field">
											<span class="rn-field__label">New title</span>
											<cdx-text-input v-model="parkRow.newTitle"></cdx-text-input>
										</label>
										<span v-else class="rn-hint">
											{{ titleLine( parkRow ) }}
											<button type="button" class="rn-link" @click="editTitle( parkRow )">Change</button>
										</span>
									</template>
								</template>
							</div>
						</li>
					</ul>
					<span v-if="parkNamed" class="rn-hint">
						{{ shared.correction ? 'Every ' + words.member : 'Attractions that are still open' }} will link the {{ words.head }} by its new name<template v-if="requalified.length">,
						and {{ requalified.length }} {{ requalified.length === 1 ? 'title that names' : 'titles that name' }}
						the {{ words.head }} will move with it</template>.<template v-if="!shared.correction"> Closed attractions keep their links, which reach the park through the redirect.</template>
					</span>
				</div>

				<!-- A product or manufacturer is only corrected: nothing to set here but a redirected link. -->
				<div v-if="!catalogue || ( oldParkTitles.length && !parkNamed )" class="rn-shared">
					<cdx-checkbox v-if="!catalogue" v-model="shared.correction" class="rn-check">
						Correct a wrong name
						<template #description>
							Use this when the old name was a mistake. The page moves, with no past name, date or sentence added.
						</template>
					</cdx-checkbox>

					<template v-if="!shared.correction">
					<label class="rn-field">
						<span class="rn-field__label">When {{ named.length + ( parkNamed ? 1 : 0 ) > 1 ? 'they were' : 'it was' }} renamed</span>
						<cdx-text-input
							v-model="shared.date"
							placeholder="2026, or 26 September 2026"
							:status="dateProblem ? 'error' : 'default'"
						></cdx-text-input>
						<span v-if="dateProblem" class="rn-problem">{{ dateProblem }}</span>
						<span v-else class="rn-hint">The infobox takes the year. Give the day too if you know it.</span>
					</label>

					<cdx-checkbox v-model="shared.sentence" class="rn-check">
						Add a sentence about the rename to {{ kind === 'park' ? 'each article' : 'the article' }}
						<template #description>
							It goes at the end of the History section, or after the opening text if there isn’t one.
						</template>
					</cdx-checkbox>

					<template v-if="shared.sentence">
						<template v-if="parkNamed">
							<label class="rn-field">
								<span class="rn-field__label">Why the park was renamed (optional)</span>
								<cdx-text-input
									v-model="shared.parkReason"
									placeholder="after its sale to the Eddy Group"
								></cdx-text-input>
								<span class="rn-hint">Finishes the sentence, in your own words.</span>
							</label>
							<p v-if="parkSentencePreview" class="rn-preview">{{ parkSentencePreview }}</p>
						</template>
						<template v-if="named.length">
							<label class="rn-field">
								<span class="rn-field__label">{{ parkNamed ? 'Why the attractions were renamed (optional)' : 'Reason (optional)' }}</span>
								<cdx-text-input
									v-model="shared.reason"
									placeholder="as part of the park’s rebrand"
								></cdx-text-input>
								<span class="rn-hint">Finishes the sentence, in your own words.</span>
							</label>
							<p v-if="sentencePreview" class="rn-preview">{{ sentencePreview }}</p>
						</template>

						<fieldset class="rn-source">
							<legend class="rn-field__label">Source (optional)</legend>
							<cdx-text-input v-model="shared.source.url" placeholder="https://…" aria-label="Address"></cdx-text-input>
							<template v-if="shared.source.url.trim()">
								<cdx-text-input v-model="shared.source.title" placeholder="Title, as the page gives it" aria-label="Title"></cdx-text-input>
								<div class="rn-source__pair">
									<cdx-text-input v-model="shared.source.website" placeholder="Website" aria-label="Website"></cdx-text-input>
									<cdx-text-input v-model="shared.source.date" placeholder="Published (YYYY-MM-DD)" aria-label="Published"></cdx-text-input>
								</div>
							</template>
							<span v-if="sourceError" class="rn-problem">{{ sourceError }}</span>
						</fieldset>
					</template>
					</template>

					<cdx-checkbox v-if="oldParkTitles.length && !parkNamed" v-model="shared.parkLinks" class="rn-check">
						Link the {{ words.head }} as {{ park.page }}
						<template #description>
							{{ oldParkTitles.join( ' and ' ) }} {{ oldParkTitles.length === 1 ? 'is a redirect' : 'are redirects' }}
							now. The infobox and the first line will link {{ park.page }} instead.
						</template>
					</cdx-checkbox>
				</div>

				<span v-if="parkRow" class="rn-field__label rn-group-label">{{ kind === 'manufacturer' ? 'Products' : 'Attractions' }}</span>
				<p v-if="parkRow && !rows.length" class="rn-hint">
					{{ kind === 'manufacturer' ? 'The wiki has no products by this manufacturer yet.' : 'The wiki has no attractions at this park yet.' }}
				</p>
				<ul v-if="rows.length" class="rn-rows">
					<li v-for="row in visibleRows" :key="row.id" class="rn-row">
						<div class="rn-row__old">
							<a :href="pageUrl( row.title )" target="_blank" rel="noopener">{{ oldLabel( row ) }}</a>
							<span v-if="row.closed" class="rn-row__status">{{ row.status }}</span>
						</div>
						<div class="rn-row__new">
							<p v-if="row.blocked" class="rn-hint">{{ row.blocked }}</p>
							<template v-else>
								<cdx-text-input
									v-model="row.newName"
									:aria-label="'New name for ' + ( row.name || row.title )"
									placeholder="New name"
									:status="rowProblem( row ) ? 'error' : 'default'"
								></cdx-text-input>
								<span v-if="rowProblem( row )" class="rn-problem">{{ rowProblem( row ) }}</span>
								<template v-if="showsTitle( row )">
									<label v-if="row.titleEdited" class="rn-field">
										<span class="rn-field__label">New title</span>
										<cdx-text-input v-model="row.newTitle"></cdx-text-input>
									</label>
									<span v-else class="rn-hint">
										{{ titleLine( row ) }}
										<button type="button" class="rn-link" @click="editTitle( row )">Change</button>
									</span>
								</template>
							</template>
						</div>
					</li>
				</ul>
				<button
					v-if="closedCount && !showClosed"
					type="button"
					class="rn-link rn-more"
					@click="showClosed = true"
				>
					Show {{ closedCount }} closed {{ closedCount === 1 ? 'attraction' : 'attractions' }}
				</button>
			</template>

			<!-- ── 2. what will happen, then how it went ────────────────── -->
			<template v-else>
				<p class="rn-summary">
					{{ summaryText }}
					<button v-if="stage === 'review'" type="button" class="rn-link" @click="stage = 'names'">Change</button>
				</p>

				<ol class="rn-steps">
					<li v-if="parkMove" class="rn-step">
						<div class="rn-step__line">
							<span class="rn-step__text">
								<strong>{{ fromLabel( parkMove ) }}</strong> → <strong>{{ toLabel( parkMove ) }}</strong>
							</span>
							<span class="rn-state" :class="stateClass( parkState )">{{ stateText( parkState, parkRow.error || parkError ) }}</span>
						</div>
						<ul class="rn-changes">
							<li v-if="parkMove.to !== parkMove.row.title">
								Moves to <strong>{{ parkMove.to }}</strong>, leaving “{{ parkMove.row.title }}” as a redirect
							</li>
							<li v-else>Keeps its title</li>
							<li v-if="parkPlan.rename.text === parkText">The article already uses this name, so it isn’t edited.</li>
							<li v-if="parkPlan.rename.names.length">
								Infobox:
								<template v-for="( n, i ) in parkPlan.rename.names" :key="n"><code>{{ n }}</code>{{ i < parkPlan.rename.names.length - 1 ? ', ' : '' }}</template>
							</li>
							<li v-if="parkPlan.rename.lead">First line: {{ shorten( plain( parkPlan.rename.lead.after ) ) }}</li>
							<li v-else-if="!parkPlan.rename.leadSame" class="rn-warn">Couldn’t find the name in the first line, so it’s left as it is. Change it by hand.</li>
							<li v-if="parkPlan.rename.paragraph">
								{{ parkPlan.rename.where === 'history' ? 'End of the History section' : 'After the opening text' }}:
								{{ plain( parkPlan.rename.paragraph ) }}
							</li>
							<li v-for="c in parkPlan.changes" :key="c.from">
								Table: <code>{{ c.before }}</code> → <code>{{ c.after }}</code>
							</li>
							<li v-if="parkPlan.resorted">The tables stay A–Z</li>
							<li v-for="c in parkPlan.links" :key="c.before">
								<code>{{ c.before }}</code> → <code>{{ c.after }}</code>
							</li>
							<li v-if="parkCategory" class="rn-hint">
								{{ parkCategory }} keeps its name, and the photos in it stay there.
							</li>
						</ul>
					</li>

					<li v-for="plan in renamePlans" :key="plan.row.id" class="rn-step">
						<div class="rn-step__line">
							<span class="rn-step__text">
								<strong>{{ fromLabel( plan ) }}</strong> → <strong>{{ toLabel( plan ) }}</strong>
							</span>
							<span class="rn-state" :class="stateClass( plan.row.state )">{{ stateText( plan.row.state, plan.row.error ) }}</span>
						</div>
						<ul class="rn-changes">
							<li v-if="plan.to !== plan.row.title">
								Moves to <strong>{{ plan.to }}</strong>, leaving “{{ plan.row.title }}” as a redirect
							</li>
							<li v-else>Keeps its title</li>
							<li v-if="plan.result.text === plan.row.text">The article already uses this name, so it isn’t edited.</li>
							<li v-if="plan.result.names.length || plan.result.park">
								Infobox:
								<template v-for="( n, i ) in plan.result.names" :key="n"><code>{{ n }}</code>{{ i < plan.result.names.length - 1 ? ', ' : '' }}</template>
								<template v-if="plan.result.park">{{ plan.result.names.length ? ', and the park link' : 'the park link' }}</template>
							</li>
							<li v-if="plan.result.lead">First line: {{ shorten( plain( plan.result.lead.after ) ) }}</li>
							<li v-else-if="!plan.result.leadSame" class="rn-warn">Couldn’t find the name in the first line, so it’s left as it is. Change it by hand.</li>
							<li v-if="plan.result.paragraph">
								{{ plan.result.where === 'history' ? 'End of the History section' : 'After the opening text' }}:
								{{ plain( plan.result.paragraph ) }}
							</li>
						</ul>
					</li>

					<li v-if="relinkPlans.length" class="rn-step">
						<div class="rn-step__line">
							<span class="rn-step__text">
								Link {{ parkMove.to }} on {{ relinkPlans.length }}
								{{ relinkPlans.length === 1 ? words.member + ' that keeps its name' : words.members + ' that keep their names' }}
							</span>
							<span class="rn-state" :class="stateClass( relinkState )">{{ stateText( relinkState ) }}</span>
						</div>
						<ul class="rn-changes">
							<li v-for="plan in relinkPlans" :key="plan.row.id">
								{{ plan.row.name || plan.row.title }}: {{ relinkText( plan ) }}
								<span v-if="plan.row.state === 'failed'" class="rn-problem">{{ plan.row.error }}</span>
							</li>
							<li v-for="row in requalifyTaken" :key="'t' + row.id" class="rn-warn">
								{{ row.name || row.title }} keeps its title, since {{ requalifyTo( row ) }} is taken.
							</li>
						</ul>
					</li>

					<li v-if="catPlan.some( function ( c ) { return c.move || c.taken; } )" class="rn-step">
						<div class="rn-step__line">
							<span class="rn-step__text">
								Move {{ catMoves.length }} {{ catMoves.length === 1 ? 'category' : 'categories' }} to the new
								{{ renameCount === 1 && !parkMove ? 'name' : 'names' }}, leaving redirects
							</span>
							<span class="rn-state" :class="stateClass( steps.cats )">{{ stateText( steps.cats ) }}</span>
						</div>
						<ul class="rn-changes">
							<template v-for="c in catPlan" :key="c.from">
								<li v-if="c.move">
									{{ c.from }} → {{ c.to }}
									<span v-if="c.state === 'failed'" class="rn-problem">{{ c.error }}</span>
								</li>
								<li v-else-if="c.taken" class="rn-warn">
									{{ c.to }} exists already, so {{ c.from }} isn’t moved. Merge them by hand.
								</li>
							</template>
							<li class="rn-hint">
								Infoboxes file their pages under the new names once the pages are refreshed, below.
								Pages tagged with an old category by hand are listed at the end.
							</li>
						</ul>
					</li>

					<template v-if="!parkMove">
						<li v-if="parkPlan.changes.length || parkPlan.links.length" class="rn-step">
							<div class="rn-step__line">
								<span v-if="parkPlan.changes.length" class="rn-step__text">
									Change {{ parkPlan.changes.length }} {{ parkPlan.changes.length === 1 ? 'row' : 'rows' }}
									in the tables on {{ park.page }}{{ parkPlan.resorted ? ', keeping them A–Z' : '' }}
								</span>
								<span v-else class="rn-step__text">Change {{ park.page }}’s categories</span>
								<span class="rn-state" :class="stateClass( steps.park )">{{ stateText( steps.park, parkError ) }}</span>
							</div>
							<ul class="rn-changes">
								<li v-for="c in parkPlan.changes.concat( parkPlan.links )" :key="c.before">
									<code>{{ c.before }}</code> → <code>{{ c.after }}</code>
								</li>
							</ul>
						</li>
						<li v-else-if="park" class="rn-step">
							<span class="rn-step__text rn-hint">
								{{ park.page }} has no table row linking {{ renamePlans.length === 1 ? 'it' : 'them' }}, so it isn’t edited.
							</span>
						</li>
					</template>

					<li v-if="purgeTitles.length" class="rn-step">
						<div class="rn-step__line">
							<span class="rn-step__text">
								Refresh {{ purgeTitles.length }} {{ purgeTitles.length === 1 ? 'page' : 'pages' }}, so navplates,
								lists{{ catalogue ? ' and categories' : '' }} show the new {{ renameCount === 1 ? 'name' : 'names' }}
							</span>
							<span class="rn-state" :class="stateClass( steps.purge )">{{ stateText( steps.purge ) }}</span>
						</div>
					</li>

					<li class="rn-step">
						<div class="rn-step__line">
							<span class="rn-step__text">List the pages whose text still links an old title{{ catalogue ? ' or names an old category' : '' }}</span>
							<span class="rn-state" :class="stateClass( steps.check )">{{ stateText( steps.check ) }}</span>
						</div>
					</li>
				</ol>

				<cdx-message v-if="stage === 'review' && actionCount > MANY" type="notice" :inline="true" class="rn-message">
					That’s {{ actionCount }} moves and edits, made one after another. Keep this tab open until it finishes.
				</cdx-message>

				<template v-if="stage === 'done'">
					<cdx-message v-if="parkRow && parkRow.state === 'failed'" type="error" class="rn-message">
						The park couldn’t be moved, so nothing else was changed.
					</cdx-message>
					<cdx-message v-else-if="failed" type="warning" class="rn-message">
						{{ failed }} {{ failed === 1 ? 'step' : 'steps' }} failed, marked above.
					</cdx-message>
					<cdx-message v-else type="success" class="rn-message">
						Done. {{ doneText }}
					</cdx-message>
					<div v-if="leftover.length" class="rn-leftover">
						<p class="rn-leftover__intro">
							<template v-if="catalogue">
								These pages still link the old titles or sit in an old category. The links work
								through the redirects, but some show the wrong names, and the attraction browser’s
								filters offer each spelling separately until they all match.
							</template>
							<template v-else>
								These pages still link the old titles. The links work through the redirects, but
								some show the old names.
							</template>
							<template v-if="shared.correction">Use the new names on any that show a wrong one.</template>
							<template v-else>Use the new names where the sentence is about now, and
							leave the ones about the past.</template>
						</p>
						<ul class="rn-steps">
							<li v-for="l in leftover" :key="l.title" class="rn-step">
								<div class="rn-step__line">
									<span class="rn-step__text">
										<a :href="editUrl( l.title )" target="_blank" rel="noopener">{{ l.title }}</a>
									</span>
									<span v-if="l.state" class="rn-state" :class="stateClass( l.state )">{{ stateText( l.state, l.error ) }}</span>
									<button v-else type="button" class="rn-link" :disabled="relabelling" @click="relabelPages( [ l ] )">
										Use the new names here
									</button>
								</div>
								<ul class="rn-changes">
									<li v-for="c in l.changes" :key="c.before">
										<code>{{ c.before }}</code> → <code>{{ c.after }}</code>
									</li>
								</ul>
							</li>
						</ul>
						<button
							v-if="leftover.filter( function ( l ) { return !l.state; } ).length > 1"
							type="button"
							class="rn-link rn-more"
							:disabled="relabelling"
							@click="relabelPages( leftover )"
						>
							Use the new names on all {{ leftover.filter( function ( l ) { return !l.state; } ).length }} pages
						</button>
					</div>
				</template>
			</template>
		</template>
	</cdx-dialog>
</template>

<script>
// A rename, as Alex did them by hand: move the page leaving a redirect, add
// the new name to the infobox's name slots with From and To, change the first
// line, say in the article when it happened, and fix the park page's table.
//
// From a park page every attraction at the park is listed, so a park that
// renamed all of its slides at once (Raging Waters Sydney → Sydney Action
// Park, 2026) is one dialog rather than fifteen. From an article it is the
// same dialog with one row.
//
// The park itself can be renamed in the same dialog, alone or with its
// attractions. Its page moves first, and nothing else runs if that fails.
// Each attraction still open then links the park by its new title, and a
// title like "Bombora (Raging Waters Sydney)" moves with it. Closed ones are
// left alone: their links go through the redirect, and say what the park
// was called while they were there.
//
// "Correct a wrong name" is the same run for a name that was a mistake: no
// past name, date or sentence, and closed attractions follow the park too,
// since it was never called that. The name may not change at all, when only
// the title was wrong ("Reef", whose article already says The Reef).
//
// Products and manufacturers are corrected the same way, and only corrected:
// their infoboxes keep no past names. A product page is the one-row dialog,
// with its manufacturer as the "park"; a manufacturer page lists its products
// as a park lists its attractions, and "Twister (Heinz Fahtz product)" moves
// with it. Both also move the categories named after the old titles
// (attractions only join Category:<product> when that page exists), refresh
// the installations so their infoboxes file them under the new names, and
// list what is still in an old category by hand.
//
// Nothing runs until the person has seen every change. The sentence it writes
// is a start: the person is expected to add to it.
const { defineComponent, ref, reactive, computed, watch, nextTick } = require( 'vue' );
const { CdxDialog, CdxMessage, CdxTextInput, CdxCheckbox } = require( '@wikimedia/codex' );
const wt = require( './rename-wikitext.js' );

const api = new mw.Api();

const ATTRACTION_TABLES = [ 'Water_Slides', 'Rides', 'Roller_Coasters' ];
const PRODUCT_TABLES = [ 'Water_Slide_Products', 'Ride_Products', 'Roller_Coaster_Products' ];
// A long title list in one cargoquery outgrows the URL.
const CARGO_TITLES = 10;
// Category members to check after a run: articles, files, templates, subcategories.
const MEMBER_NS = '0|6|10|14';

// The words each kind of page uses for its head and its rows.
const WORDS = {
	park: { head: 'park', member: 'attraction', members: 'attractions' },
	attraction: { head: 'park', member: 'attraction', members: 'attractions' },
	manufacturer: { head: 'manufacturer', member: 'product', members: 'products' },
	product: { head: 'manufacturer', member: 'product', members: 'products' }
};
const CLOSED = /^(defunct|removed|demolished)$/i;
// MediaWiki's rate limits count per minute.
const RATE_WAIT_MS = 30000;
const RATE_RETRIES = 4;
// A purge with forcelinkupdate re-parses every page in it.
const PURGE_CHUNK = 10;
// The purge's links update runs after its response is sent.
const SETTLE_MS = 3000;
const MANY = 10;
const DRAFT_PREFIX = 'cp-rename:';
// Every move and edit carries this change tag once it exists at Special:Tags,
// so the patrol tool can gather a rename's edits into one batch. An undefined
// tag would refuse the whole write, so it's only sent once the wiki lists it.
const TAG = 'rename';
let tagP = null;
function tagParam() {
	if ( !tagP ) {
		tagP = settle( api.get( { action: 'query', list: 'tags', tgprop: 'defined', tglimit: 'max', formatversion: 2 } ) ).then( function ( d ) {
			return ( ( d.query && d.query.tags ) || [] ).some( function ( t ) { return t.name === TAG && t.defined; } ) ? TAG : '';
		}, function () { return ''; } );
	}
	return tagP;
}
function tagged( params ) {
	return tagParam().then( function ( t ) { return t ? Object.assign( params, { tags: t } ) : params; } );
}

function settle( jq ) {
	return new Promise( function ( resolve, reject ) {
		jq.then( resolve, function ( code, data ) { reject( { code: code, data: data } ); } );
	} );
}

function wait( ms ) {
	return new Promise( function ( r ) { setTimeout( r, ms ); } );
}

function chunks( list, size ) {
	const out = [];
	for ( let i = 0; i < list.length; i += size ) { out.push( list.slice( i, i + size ) ); }
	return out;
}

function withRetry( fn, onWait ) {
	const attempt = function ( n ) {
		return fn().catch( function ( err ) {
			if ( err && err.code === 'ratelimited' && n < RATE_RETRIES ) {
				if ( onWait ) { onWait( true ); }
				return wait( RATE_WAIT_MS ).then( function () {
					if ( onWait ) { onWait( false ); }
					return attempt( n + 1 );
				} );
			}
			throw err;
		} );
	};
	return attempt( 0 );
}

function errorText( err, what ) {
	const code = err && err.code;
	if ( code === 'assertuserfailed' || code === 'assertnameduserfailed' ) {
		return 'You’ve been signed out. Sign in again in another tab.';
	}
	if ( code === 'articleexists' ) { return 'A page with the new title exists now. Nothing was changed.'; }
	if ( code === 'editconflict' ) { return 'Someone edited it at the same moment. Change it by hand.'; }
	if ( ( err && err.message === 'unreadable' ) || ( code && code.message === 'unreadable' ) ) { return 'The article changed and can’t be renamed automatically now.'; }
	const info = err && err.data && err.data.error && err.data.error.info;
	return 'Couldn’t ' + what + ( info ? ': ' + info : '.' );
}

// Cargo reads a list field's name anywhere in a WHERE string, literals
// included, and kills the query: "Multi Mover (ETF Product)" would. A
// backslash breaks the word, and MySQL drops it again. The list is
// Module:CargoUtils's LIST_FIELD_NAMES, and the rule its defused().
const LIST_FIELD_NAMES = [ 'Attraction', 'Type', 'Product', 'Product_Variant', 'Class', 'Track_Material',
	'Support_Material', 'Lift_Launch', 'Restraints', 'Containment', 'Slide_Material', 'Riders_Tube', 'Element' ];
const MYSQL_ESCAPES = '0\'"bnrtZN\\%_';

function defused( word ) {
	for ( let i = 1; i < word.length; i++ ) {
		if ( MYSQL_ESCAPES.indexOf( word[ i ] ) === -1 ) { return word.slice( 0, i ) + '\\' + word.slice( i ); }
	}
	return word;
}

function escapeSql( value ) {
	return String( value == null ? '' : value ).replace( /\\/g, '\\\\' ).replace( /'/g, "\\'" )
		.replace( /[A-Za-z][A-Za-z_]*/g, function ( w ) { return LIST_FIELD_NAMES.indexOf( w ) !== -1 ? defused( w ) : w; } );
}

// "[[Title]]" or "[[Title|…" anywhere in the column, for each title.
function linkClause( column, titles, op ) {
	return titles.map( function ( t ) {
		const e = escapeSql( t ).replace( /%/g, '\\%' ).replace( /_/g, '\\_' );
		return column + ' ' + op + " '%[[" + e + "]]%' OR " + column + ' ' + op + " '%[[" + e + "|%'";
	} ).join( ' OR ' );
}

function today() {
	const d = new Date();
	const two = function ( n ) { return ( n < 10 ? '0' : '' ) + n; };
	return d.getFullYear() + '-' + two( d.getMonth() + 1 ) + '-' + two( d.getDate() );
}

function readDraft( key ) {
	try {
		return JSON.parse( window.localStorage.getItem( DRAFT_PREFIX + key ) || 'null' );
	} catch ( e ) {
		return null;
	}
}

function writeDraft( key, value ) {
	try {
		if ( value ) {
			window.localStorage.setItem( DRAFT_PREFIX + key, JSON.stringify( value ) );
		} else {
			window.localStorage.removeItem( DRAFT_PREFIX + key );
		}
	} catch ( e ) {}
}

/** Current wikitext of each title, 50 to a request: title → text. */
function contents( titles ) {
	const map = {};
	return chunks( titles, 50 ).reduce( function ( p, chunk ) {
		return p.then( function () {
			return settle( api.get( {
				action: 'query', titles: chunk.join( '|' ), prop: 'revisions',
				rvprop: 'content', rvslots: 'main', formatversion: 2
			} ) ).then( function ( d ) {
				( ( d.query && d.query.pages ) || [] ).forEach( function ( pg ) {
					const rev = pg.revisions && pg.revisions[ 0 ];
					if ( rev && rev.slots && rev.slots.main ) { map[ pg.title ] = rev.slots.main.content; }
				} );
			} );
		} );
	}, Promise.resolve() ).then( function () { return map; } );
}

/**
 * Pages whose wikitext or templates link a title, redirects left out.
 * Articles and templates only: file pages are left alone (ImageGallery/data
 * finds photos through the redirect), and talk pages are a record.
 */
function backlinks( title, namespaces ) {
	const out = [];
	const more = function ( cont ) {
		return settle( api.get( Object.assign( {
			action: 'query', list: 'backlinks', bltitle: title, bllimit: 'max',
			blnamespace: namespaces || '0|10', blfilterredir: 'nonredirects', formatversion: 2
		}, cont || {} ) ) ).then( function ( d ) {
			Array.prototype.push.apply( out, ( d.query && d.query.backlinks ) || [] );
			return d.continue ? more( d.continue ) : out;
		} );
	};
	return more();
}

module.exports = exports = defineComponent( {
	name: 'RenameDialog',
	components: { CdxDialog, CdxMessage, CdxTextInput, CdxCheckbox },

	setup() {
		const isOpen = ref( false );
		const loading = ref( true );
		const fatal = ref( '' );
		const page = ref( '' );
		const kind = ref( 'park' );
		const stage = ref( 'names' ); // names → review → running → done
		const park = ref( null ); // { page, name, titles }
		const parkText = ref( '' );
		const parkRow = ref( null ); // the park's own row, from a park page
		const parkLinkers = ref( [] ); // articles linking the park's title
		const parkCategory = ref( '' ); // its photo category, when it has one
		const installs = ref( [] ); // attractions built by the manufacturer or to the product, to refresh
		const rows = ref( [] );
		const siblings = ref( [] ); // every title Cargo has at the park
		const showClosed = ref( false );
		const exists = ref( {} ); // title → { taken, redirectTo }
		const shared = reactive( {
			correction: false, date: '', reason: '', parkReason: '', sentence: true, parkLinks: true,
			source: { url: '', title: '', website: '', date: '' }
		} );
		const steps = reactive( { park: '', cats: '', purge: '', check: '' } );
		const parkError = ref( '' );
		const leftover = ref( [] ); // { title, changes, state, error }
		const relabelling = ref( false );
		let finished = []; // { from, to, oldName, name } for each page moved
		const frozen = ref( null ); // the plans as they were when the run started
		const frozenPark = ref( null ); // and the park's move
		const frozenCats = ref( null ); // and the categories'

		// Products and manufacturers: correction only, with categories.
		const catalogue = computed( function () { return kind.value === 'product' || kind.value === 'manufacturer'; } );
		const words = computed( function () { return WORDS[ kind.value ]; } );
		function profile() { return catalogue.value ? wt.PROFILES.manufacturer : wt.PROFILES.park; }

		let runTag = ''; // the change tag, settled before anything is written
		let openSeq = 0;
		let nextId = 1;
		let existsTimer = null;

		// ── the names stage ─────────────────────────────────────────────────

		function isNamed( row ) {
			const n = row.newName.trim();
			if ( row.blocked || !n ) { return false; }
			// A correction can change only the capitals, or only the title.
			if ( !shared.correction ) { return !wt.sameName( n, row.name ); }
			const t = row.titleEdited ? wt.titleKey( row.newTitle ) : candidates( row )[ 0 ];
			return n !== row.name || ( !!t && t !== row.title );
		}

		// Whether a row shows its title line: once it's named, and on a
		// correction as soon as it has a name, since the title may be all
		// that's wrong ("Kite Flyer", which should say Zamperla).
		function showsTitle( row ) {
			return isNamed( row ) || ( shared.correction && !row.blocked && !!row.newName.trim() );
		}

		const named = computed( function () { return rows.value.filter( isNamed ); } );

		const parkNamed = computed( function () { return !!parkRow.value && isNamed( parkRow.value ); } );

		// The park's new title and name, once it has both. A title that's
		// still being checked or is wrong leaves it null.
		const newPark = computed( function () {
			if ( !parkNamed.value ) { return null; }
			const t = rowTitle( parkRow.value );
			return t ? { page: t, name: parkRow.value.newName.trim() } : null;
		} );

		// Every title and name the park went by: what an attraction's title
		// or link might still use.
		function parkNames() {
			return park.value ? park.value.titles.concat( [ park.value.name ] ) : [];
		}

		// An attraction the park's new name reaches: still open, or any at all
		// when the old name was a mistake; not renamed itself, and readable.
		function follows( row ) {
			return !!parkRow.value && ( !row.closed || shared.correction ) && !row.blocked && !isNamed( row );
		}

		function requalifyTo( row ) {
			return parkNamed.value ? wt.requalify( row.title, parkNames(), parkRow.value.newName, profile() ) : '';
		}

		// Attractions whose title names the park, and the title each moves to
		// when it's free. One that's taken keeps its title.
		const requalified = computed( function () {
			return rows.value.filter( function ( r ) { return follows( r ) && requalifyTo( r ); } );
		} );
		const requalifyTaken = computed( function () {
			return requalified.value.filter( function ( r ) { return free( requalifyTo( r ), r ) === false; } );
		} );

		const visibleRows = computed( function () {
			return rows.value.filter( function ( r ) {
				return kind.value !== 'park' || !r.closed || showClosed.value || r.newName.trim();
			} );
		} );

		const closedCount = computed( function () {
			return rows.value.filter( function ( r ) { return r.closed && !r.newName.trim(); } ).length;
		} );

		// A title is free when nothing is there, or when what's there is a
		// redirect to this very page: MediaWiki moves over that.
		function free( title, row ) {
			if ( title === row.title ) { return true; }
			const e = exists.value[ title ];
			if ( !e ) { return undefined; }
			return !e.taken || e.redirectTo === row.title;
		}

		// A park is told apart by its title alone; an attraction by the park,
		// under its new name when it has one.
		// A product by its manufacturer: "(Maker product)".
		function candidates( row ) {
			if ( row.isPark ) { return wt.suggestTitles( row.newName, '' ); }
			const parkName = parkNamed.value ? parkRow.value.newName.trim() : park.value ? park.value.name : '';
			return catalogue.value ? wt.suggestProductTitles( row.newName, parkName, row.title, parkNames() ) :
				wt.suggestTitles( row.newName, parkName );
		}

		// The title a row moves to: what the person typed, else the first
		// suggestion that's free. Undefined while the wiki is being asked.
		function rowTitle( row ) {
			if ( row.titleEdited ) { return wt.titleKey( row.newTitle ); }
			const list = candidates( row );
			for ( let i = 0; i < list.length; i++ ) {
				const f = free( list[ i ], row );
				if ( f === undefined ) { return undefined; }
				if ( f ) { return list[ i ]; }
			}
			return '';
		}

		function titleLine( row ) {
			const t = rowTitle( row );
			if ( t === undefined ) { return 'Checking the title…'; }
			if ( t === row.title ) { return 'Keeps its title.'; }
			const first = candidates( row )[ 0 ];
			return 'Moves to ' + t + ( t !== first ? ', since ' + first + ' is taken.' : '.' );
		}

		function rowProblem( row ) {
			if ( !isNamed( row ) && !( row.titleEdited && showsTitle( row ) ) ) { return ''; }
			if ( /[[\]{}|#<>]/.test( row.newName ) ) { return 'A name can’t contain [ ] { } | # < or >.'; }
			const t = rowTitle( row );
			if ( t === undefined ) { return ''; }
			if ( !t ) {
				const list = candidates( row );
				return row.titleEdited ? 'Give it a title.' : list.length === 1 ? list[ 0 ] + ' is taken. Change the title.' :
					'Both ' + list.join( ' and ' ) + ' are taken. Change the title.';
			}
			const parsed = mw.Title.newFromText( t );
			if ( !parsed || parsed.getNamespaceId() !== 0 ) { return 'That title won’t work. Keep it an article title.'; }
			if ( free( t, row ) === false ) { return 'A page called ' + t + ' already exists.'; }
			if ( t === row.title && row.newName.trim() === row.name ) { return row.titleEdited ? 'That’s already its name and title.' : ''; }
			const clash = moving().filter( function ( m ) { return m.row !== row && m.to === t; } )[ 0 ];
			if ( clash ) { return ( clash.row.name || clash.row.title ) + ' would move to the same title.'; }
			return '';
		}

		// Every page that would move, and where to: for telling two apart.
		function moving() {
			const out = [];
			if ( parkNamed.value ) { out.push( { row: parkRow.value, to: rowTitle( parkRow.value ) } ); }
			named.value.forEach( function ( r ) { out.push( { row: r, to: rowTitle( r ) } ); } );
			requalified.value.forEach( function ( r ) { out.push( { row: r, to: requalifyTo( r ) } ); } );
			return out;
		}

		function editTitle( row ) {
			row.newTitle = rowTitle( row ) || candidates( row )[ 0 ] || '';
			row.titleEdited = true;
		}

		// Ask the wiki about every title a named row might move to.
		function checkTitles() {
			const want = [];
			const ask = function ( t ) {
				if ( t && !( t in exists.value ) && want.indexOf( t ) === -1 && mw.Title.newFromText( t ) ) { want.push( t ); }
			};
			rows.value.concat( parkRow.value ? [ parkRow.value ] : [] ).filter( showsTitle ).forEach( function ( r ) {
				( r.titleEdited ? [ wt.titleKey( r.newTitle ) ] : candidates( r ) ).forEach( ask );
			} );
			requalified.value.forEach( function ( r ) { ask( requalifyTo( r ) ); } );
			catPairs( moving() ).forEach( function ( c ) { ask( c.from ); ask( c.to ); } );
			if ( !want.length ) { return; }
			chunks( want, 50 ).forEach( function ( chunk ) {
				settle( api.get( { action: 'query', titles: chunk.join( '|' ), redirects: 1, formatversion: 2 } ) ).then( function ( d ) {
					const next = Object.assign( {}, exists.value );
					const via = {};
					( ( d.query && d.query.redirects ) || [] ).forEach( function ( r ) { via[ r.from ] = r.to; } );
					const normal = {};
					( ( d.query && d.query.normalized ) || [] ).forEach( function ( n ) { normal[ n.from ] = n.to; } );
					chunk.forEach( function ( t ) {
						const asked = normal[ t ] || t;
						if ( via[ asked ] ) {
							next[ t ] = { taken: true, redirectTo: via[ asked ] };
							return;
						}
						const pg = ( ( d.query && d.query.pages ) || [] ).filter( function ( p ) { return p.title === asked; } )[ 0 ];
						next[ t ] = { taken: !!pg && !pg.missing && !pg.invalid };
					} );
					exists.value = next;
					// A title settled can name more to ask about: the
					// manufacturer's categories wait on its new title.
					checkTitles();
				} ).catch( function () {} );
			} );
		}

		// A new stage starts at its top, not where the last one was scrolled to.
		watch( stage, function () {
			nextTick( function () {
				const body = typeof document !== 'undefined' && document.querySelector( '.rn-dialog .cdx-dialog__body' );
				if ( body && stage.value !== 'running' && stage.value !== 'done' ) { body.scrollTop = 0; }
			} );
		} );

		watch( function () {
			const p = parkRow.value;
			return rows.value.concat( p ? [ p ] : [] ).filter( showsTitle ).map( function ( r ) {
				return r.newName + '\n' + ( r.titleEdited ? r.newTitle : '' );
			} ).join( '\n' );
		}, function () {
			clearTimeout( existsTimer );
			existsTimer = setTimeout( checkTitles, 350 );
		} );

		// From an article whose title is what's wrong, the name it already
		// has is the answer: "Reef" says The Reef, so the box fills in that.
		watch( function () { return shared.correction; }, function ( on ) {
			const row = kind.value === 'attraction' ? rows.value[ 0 ] : null;
			if ( !row || row.blocked ) { return; }
			const bare = row.title.replace( /\s*\([^)]*\)$/, '' );
			if ( on && !row.newName.trim() && bare !== row.name ) {
				row.newName = row.name;
			} else if ( !on && row.newName === row.name ) {
				row.newName = '';
			}
		} );

		const dateInfo = computed( function () { return wt.readDate( shared.date ); } );
		// A correction has no date: everything past the names stage asks this.
		const dated = computed( function () { return shared.correction || !!dateInfo.value; } );
		const dateProblem = computed( function () {
			return shared.date.trim() && !dateInfo.value ? 'Give a year, such as 2026.' : '';
		} );
		const dateText = computed( function () {
			const d = dateInfo.value;
			return d ? d.phrase.replace( /^On /, 'on ' ).replace( /^In /, 'in ' ) : '';
		} );

		const sourceError = computed( function () {
			return shared.sentence && !shared.correction ? wt.sourceProblem( shared.source ) : '';
		} );

		function source() {
			return shared.source.url.trim() ? Object.assign( {}, shared.source, { accessDate: today() } ) : null;
		}

		// The park's old titles the named rows still link, now redirects here.
		const oldParkTitles = computed( function () {
			if ( !park.value ) { return []; }
			const out = [];
			named.value.forEach( function ( r ) {
				const link = headLink( r );
				if ( link && link.target !== park.value.page && park.value.titles.indexOf( link.target ) !== -1 &&
					out.indexOf( link.target ) === -1 ) {
					out.push( link.target );
				}
			} );
			return out;
		} );

		// How an attraction's park link changes: to the park's new title when
		// the park is renamed and the attraction is still open, else to the
		// park's title now when it links an old one and the person said so.
		// The row's link to its head: the one naming this park, or this
		// manufacturer among a product's firms; else its first.
		function headLink( row ) {
			if ( !row.info ) { return null; }
			const titles = park.value ? park.value.titles : [];
			return ( row.info.links || [] ).filter( function ( l ) { return titles.indexOf( l.target ) !== -1; } )[ 0 ] ||
				row.info.park;
		}

		function parkOption( row ) {
			const link = headLink( row );
			if ( !link || !park.value ) { return null; }
			const to = frozenPark.value ? frozenPark.value.to : newPark.value ? newPark.value.page : '';
			if ( to ) {
				return ( !row.closed || shared.correction ) && park.value.titles.indexOf( link.target ) !== -1 ?
					{ from: park.value.titles, to: to } : null;
			}
			return shared.parkLinks && oldParkTitles.value.indexOf( link.target ) !== -1 ?
				{ from: link.target, to: park.value.page } : null;
		}

		function options( row ) {
			return {
				newName: row.newName.trim(),
				correction: shared.correction,
				date: shared.date,
				reason: shared.reason,
				source: source(),
				sentence: shared.sentence,
				park: parkOption( row ),
				profile: profile()
			};
		}

		function parkOptions() {
			return {
				newName: parkRow.value.newName.trim(),
				correction: shared.correction,
				date: shared.date,
				reason: shared.parkReason,
				source: source(),
				sentence: shared.sentence,
				profile: profile()
			};
		}

		const sentencePreview = computed( function () {
			const row = named.value[ 0 ];
			if ( !row || !dateInfo.value ) { return ''; }
			const r = wt.renameArticle( row.text, options( row ) );
			return r.paragraph ? plain( r.paragraph ) : '';
		} );

		const parkSentencePreview = computed( function () {
			if ( !parkNamed.value || !dateInfo.value ) { return ''; }
			const r = wt.renamePark( parkText.value, parkOptions() );
			return r.paragraph ? plain( r.paragraph ) : '';
		} );

		const ready = computed( function () {
			const list = named.value.concat( parkNamed.value ? [ parkRow.value ] : [] );
			return list.length > 0 && dated.value && !sourceError.value &&
				list.every( function ( r ) { return rowTitle( r ) && !rowProblem( r ); } );
		} );

		// ── the review stage ────────────────────────────────────────────────

		// The park's own move, as a plan like the others.
		const parkMove = computed( function () {
			if ( frozenPark.value ) { return frozenPark.value; }
			if ( stage.value === 'names' || !newPark.value || !dated.value ) { return null; }
			return { row: parkRow.value, to: newPark.value.page, oldName: parkRow.value.name, newName: newPark.value.name };
		} );

		// One plan per attraction that changes: 'rename' when it has a new
		// name, 'relink' when only its park's name changed.
		const livePlans = computed( function () {
			if ( stage.value === 'names' || !dated.value ) { return []; }
			const out = named.value.map( function ( row ) {
				const result = wt.renameArticle( row.text, options( row ) );
				return { kind: 'rename', row: row, to: rowTitle( row ), oldName: result.oldName || row.name,
					newName: row.newName.trim(), result: result };
			} ).filter( function ( p ) { return !p.result.error; } );
			if ( !newPark.value ) { return out; }
			rows.value.filter( follows ).forEach( function ( row ) {
				const opt = parkOption( row );
				const result = opt ? wt.relinkArticle( row.text, opt, profile() ) : { park: false, lead: null };
				const q = requalifyTo( row );
				const to = q && free( q, row ) !== false ? q : row.title;
				if ( result.error || ( to === row.title && !result.park && !result.lead ) ) { return; }
				out.push( { kind: 'relink', row: row, to: to, oldName: row.name, newName: row.name, result: result } );
			} );
			return out;
		} );

		const plans = computed( function () { return frozen.value || livePlans.value; } );
		const renamePlans = computed( function () { return plans.value.filter( function ( p ) { return p.kind === 'rename'; } ); } );
		const relinkPlans = computed( function () { return plans.value.filter( function ( p ) { return p.kind === 'relink'; } ); } );
		const renameCount = computed( function () { return renamePlans.value.length + ( parkMove.value ? 1 : 0 ); } );

		// ── categories (products and manufacturers) ─────────────────────────

		// Every category an old title names, and its new name, whether or not
		// it exists: a page can be tagged with one nobody created. moves is
		// [{ row, to }], as moving() gives them. Each carries the reason its
		// own move gives.
		function catPairs( moves ) {
			if ( !catalogue.value ) { return []; }
			const out = [];
			moves.forEach( function ( m ) {
				if ( !m.to || m.to === m.row.title ) { return; }
				const name = m.row.isPark || isNamed( m.row ) ? m.row.newName.trim() : m.row.name;
				const reason = correctedOr( 'Renamed ', { oldName: m.row.name, newName: name, row: m.row, to: m.to } ) + ', with Rename';
				if ( m.row.isPark ) {
					wt.makerCategories( m.row.title, m.to ).forEach( function ( c ) { out.push( Object.assign( c, { reason: reason } ) ); } );
				} else {
					out.push( { from: 'Category:' + m.row.title, to: 'Category:' + m.to, reason: reason } );
				}
			} );
			return out;
		}

		// The pages moving now, for catPairs(): the plans once there are any.
		function planMoves() {
			return plans.value.map( function ( p ) { return { row: p.row, to: p.to }; } )
				.concat( parkMove.value ? [ { row: parkMove.value.row, to: parkMove.value.to } ] : [] );
		}

		// What each pair comes to. move: it exists and its new name is free;
		// taken: both exist, so the old one stays.
		const catPlan = computed( function () {
			if ( frozenCats.value ) { return frozenCats.value; }
			if ( stage.value === 'names' ) { return []; }
			return catPairs( planMoves() ).map( function ( c ) {
				const from = exists.value[ c.from ];
				const to = exists.value[ c.to ];
				const real = !!from && from.taken && !from.redirectTo;
				const free = !!to && ( !to.taken || to.redirectTo === c.from );
				return reactive( Object.assign( {}, c, { move: real && free, taken: real && !!to && !free, state: '', error: '' } ) );
			} );
		} );
		const catMoves = computed( function () { return catPlan.value.filter( function ( c ) { return c.move; } ); } );

		// What recategorise() needs: every pair, the product titles, the maker.
		function catContext() {
			const articles = {};
			planMoves().forEach( function ( m ) { if ( !m.row.isPark && m.to !== m.row.title ) { articles[ m.row.title ] = m.to; } } );
			const own = parkMove.value;
			return {
				cats: catPairs( planMoves() ),
				articles: articles,
				maker: own && kind.value === 'manufacturer' && own.to !== own.row.title ? { from: park.value.titles, to: own.to } : null
			};
		}

		const summaryText = computed( function () {
			const n = renameCount.value;
			return shared.correction ? n + ( n === 1 ? ' correction.' : ' corrections.' ) :
				n + ( n === 1 ? ' rename, ' : ' renames, ' ) + dateText.value + '.';
		} );

		// A row before anything's typed. A correction is about the page, whose
		// title may be the only thing wrong.
		function oldLabel( row ) {
			return shared.correction ? row.title : row.name || row.title;
		}

		// A change as the review and the edit summaries say it: names, or
		// titles when the name itself stayed.
		function fromLabel( p ) { return p.oldName === p.newName ? p.row.title : p.oldName; }
		function toLabel( p ) { return p.oldName === p.newName ? p.to : p.newName; }

		// What the park page's tables change for: every page that's renamed,
		// and every one that moves to a new title.
		function tableRenames( list ) {
			return list.filter( function ( p ) { return p.kind === 'rename' || p.to !== p.row.title; } ).map( function ( p ) {
				return { from: p.row.title, to: p.to, name: p.newName };
			} );
		}

		// The park page's one edit: its own rename, when there is one, then
		// the tables.
		const parkPlan = computed( function () {
			if ( !park.value || !parkText.value ) { return { text: '', changes: [], links: [], rename: null }; }
			let text = parkText.value;
			let rename = null;
			if ( parkMove.value ) {
				rename = wt.renamePark( text, parkOptions() );
				if ( !rename.error ) { text = rename.text; }
			}
			const rows = wt.renameRows( text, tableRenames( plans.value ) );
			const more = headExtras( rows.text );
			return { text: more.text, changes: rows.changes, links: more.changes, resorted: rows.resorted, rename: rename };
		} );

		// A manufacturer's page after its tables: links to "X (Old product)"
		// that weren't rows, red ones included, and its own categories.
		function headExtras( text ) {
			if ( !catalogue.value ) { return { text: text, changes: [] }; }
			let changes = [];
			const own = parkMove.value;
			if ( own && kind.value === 'manufacturer' && own.to !== own.row.title ) {
				const q = wt.requalifyLinks( text, parkNames(), wt.titleKey( own.to ) );
				text = q.text;
				changes = q.changes;
			}
			const c = wt.recategorise( text, catContext() );
			return { text: c.text, changes: changes.concat( c.changes ) };
		}

		// The park, everything Cargo has there under its new title, and each
		// renamed page: every navplate at the park lists the names. With the
		// park renamed, every article that links it too: their lists name it.
		const purgeTitles = computed( function () {
			const moved = {};
			plans.value.forEach( function ( p ) { moved[ p.row.title ] = p.to; } );
			if ( parkMove.value ) { moved[ parkMove.value.row.title ] = parkMove.value.to; }
			const out = [];
			const add = function ( title ) {
				const t = moved[ title ] || title;
				if ( out.indexOf( t ) === -1 ) { out.push( t ); }
			};
			if ( park.value ) { add( park.value.page ); }
			siblings.value.concat( rows.value.map( function ( r ) { return r.title; } ) ).forEach( add );
			if ( parkMove.value ) { parkLinkers.value.forEach( add ); }
			installs.value.forEach( add );
			return out;
		} );

		const actionCount = computed( function () {
			return plans.value.reduce( function ( n, p ) { return n + ( p.to !== p.row.title ? 2 : 1 ); }, 0 ) +
				( parkMove.value ? 2 : 1 ) + catMoves.value.length * 2;
		} );

		const failed = computed( function () {
			return plans.value.filter( function ( p ) { return p.row.state === 'failed'; } ).length +
				( parkRow.value && parkRow.value.state === 'failed' ? 1 : 0 ) +
				Object.keys( steps ).filter( function ( k ) { return steps[ k ] === 'failed'; } ).length;
		} );

		// The park's step shows its move until that's done, then its edit.
		const parkState = computed( function () {
			const s = parkRow.value ? parkRow.value.state : '';
			return s && s !== 'done' ? s : steps.park;
		} );

		const relinkState = computed( function () {
			const states = relinkPlans.value.map( function ( p ) { return p.row.state; } );
			if ( !states.length || states.every( function ( s ) { return !s; } ) ) { return ''; }
			if ( states.some( function ( s ) { return s === 'working' || s === 'waiting'; } ) ) {
				return states.indexOf( 'waiting' ) !== -1 ? 'waiting' : 'working';
			}
			if ( states.indexOf( 'skipped' ) !== -1 ) { return 'skipped'; }
			if ( states.indexOf( 'failed' ) !== -1 ) { return 'failed'; }
			return states.every( function ( s ) { return s === 'done'; } ) ? 'done' : 'working';
		} );

		// "moves to Bombora (Sydney Action Park), and the infobox and first line link the park"
		function relinkText( plan ) {
			const r = plan.result;
			const h = words.value.head;
			const links = r.park && r.lead ? 'the infobox and first line link the ' + h :
				r.park ? 'the infobox links the ' + h : r.lead ? 'the first line links the ' + h : '';
			const move = plan.to !== plan.row.title ? 'moves to ' + plan.to : '';
			return move && links ? move + ', and ' + links : move || links;
		}

		const doneText = computed( function () {
			if ( shared.correction ) {
				return renameCount.value === 1 ? 'The name is corrected.' : 'The names are corrected.';
			}
			if ( parkMove.value ) {
				return renamePlans.value.length ? 'The park and its attractions have their new names.' : 'The park has its new name.';
			}
			return renamePlans.value.length === 1 ? 'The ' + words.value.member + ' has its new name.' :
				'Every ' + words.value.member + ' has its new name.';
		} );

		// ── buttons ─────────────────────────────────────────────────────────

		const primaryAction = computed( function () {
			if ( stage.value === 'names' ) {
				const n = named.value.length + ( parkNamed.value ? 1 : 0 );
				return { label: n > 1 ? 'Review ' + n + ( shared.correction ? ' corrections' : ' renames' ) : 'Review', actionType: 'progressive',
					disabled: loading.value || !!fatal.value || !ready.value };
			}
			if ( stage.value === 'done' ) {
				const to = destination();
				return to ? { label: 'Go to ' + to, actionType: 'progressive' } : { label: 'Close', actionType: 'progressive' };
			}
			const n = renameCount.value;
			const verb = shared.correction ? 'Correct' : 'Rename';
			return {
				label: stage.value === 'running' ? 'Working…' : n > 1 ? verb + ' ' + n : verb,
				actionType: 'progressive',
				disabled: stage.value === 'running' || !n
			};
		} );

		// The page this dialog was opened on, when it moved: where to go once
		// it's done.
		function destination() {
			const own = plans.value.concat( parkMove.value ? [ parkMove.value ] : [] )
				.filter( function ( p ) { return p.row.title === page.value; } )[ 0 ];
			return own && own.to !== page.value && own.row.state === 'done' ? own.to : '';
		}

		const defaultAction = computed( function () {
			if ( stage.value === 'done' ) { return null; }
			if ( stage.value === 'review' ) { return { label: 'Back' }; }
			return { label: 'Cancel', disabled: stage.value === 'running' };
		} );

		// ── reading ─────────────────────────────────────────────────────────

		function readOne( title ) {
			return settle( api.get( {
				action: 'query', titles: title, prop: 'revisions|redirects', rvprop: 'content',
				rvslots: 'main', rdlimit: 'max', redirects: 1, formatversion: 2
			} ) ).then( function ( d ) {
				const pg = d.query && d.query.pages && d.query.pages[ 0 ];
				if ( !pg || pg.missing || !pg.revisions ) { return null; }
				return {
					title: pg.title,
					text: pg.revisions[ 0 ].slots.main.content,
					redirects: ( pg.redirects || [] ).map( function ( r ) { return r.title; } )
				};
			} );
		}

		// Everything Cargo places at the park now, under any of its titles: an
		// article saved before the park moved still names the old one.
		// For a manufacturer, every product crediting it among its firms.
		function roster( titles ) {
			const where = catalogue.value ? linkClause( 'Manufacturer', titles, 'LIKE' ) : titles.map( function ( t ) {
				const e = escapeSql( t );
				return "Park='[[" + e + "]]' OR Park LIKE '[[" + e + "|%'";
			} ).join( ' OR ' );
			return Promise.all( ( catalogue.value ? PRODUCT_TABLES : ATTRACTION_TABLES ).map( function ( table ) {
				return settle( api.get( {
					action: 'cargoquery', tables: table, fields: '_pageName=page,Status=status',
					where: '_pageNamespace=0 AND (' + where + ')', limit: 500, format: 'json'
				} ) ).then( function ( d ) {
					return ( d.cargoquery || [] ).map( function ( r ) { return r.title || {}; } );
				}, function () { return []; } );
			} ) ).then( function ( lists ) { return [].concat.apply( [], lists ); } );
		}

		// Attractions credited to a manufacturer (column Manufacturer) or built
		// to a product (Product, a list field): what files them under the
		// categories that move. Ten titles a query, for the URL's sake.
		function installations( column, titles ) {
			const op = column === 'Product' ? 'HOLDS LIKE' : 'LIKE';
			const found = [];
			return chunks( titles, CARGO_TITLES ).reduce( function ( chain, chunk ) {
				return chain.then( function () {
					return Promise.all( ATTRACTION_TABLES.map( function ( table ) {
						return settle( api.get( {
							action: 'cargoquery', tables: table, fields: '_pageName=page',
							where: '_pageNamespace=0 AND (' + linkClause( column, chunk, op ) + ')', limit: 500, format: 'json'
						} ) ).then( function ( d ) {
							( d.cargoquery || [] ).forEach( function ( r ) {
								const t = r.title && r.title.page;
								if ( t && found.indexOf( t ) === -1 ) { found.push( t ); }
							} );
						}, function () {} );
					} ) );
				} );
			}, Promise.resolve() ).then( function () { return found; } );
		}

		function makeRow( title, text, status ) {
			const info = text ? wt.readAttraction( text, profile() ) : { error: 'missing' };
			const blocked = info.error === 'noinfobox' || info.error === 'missing' ? 'No ' + words.value.member + ' infobox on this page.' :
				info.error === 'several' ? 'This page has more than one infobox. Rename it by hand.' :
				info.error === 'noname' ? 'The infobox has no name.' :
				info.placeholder ? 'The title is a placeholder, so this is a move, not a rename.' : '';
			return reactive( {
				id: nextId++, title: title, text: text || '', info: info.error ? null : info,
				name: info.error ? '' : info.name, status: status || '', closed: CLOSED.test( status || '' ),
				blocked: blocked, newName: '', newTitle: '', titleEdited: false, state: '', error: ''
			} );
		}

		function makeParkRow( title, text ) {
			const info = wt.readPark( text, profile() );
			const h = words.value.head;
			const blocked = info.error === 'noinfobox' ? 'No ' + h + ' infobox on this page, so the ' + h + ' can’t be renamed here.' :
				info.error === 'several' ? 'This page has more than one infobox. Rename the ' + h + ' by hand.' :
				info.error === 'noname' ? 'The infobox has no name.' :
				info.placeholder ? 'The title is a placeholder, so this is a move, not a rename.' : '';
			return reactive( {
				id: nextId++, isPark: true, title: title, text: text, name: info.error ? '' : info.name,
				blocked: blocked, newName: '', newTitle: '', titleEdited: false, state: '', error: ''
			} );
		}

		function restore( key ) {
			const d = readDraft( key );
			if ( !d ) { return; }
			rows.value.concat( parkRow.value ? [ parkRow.value ] : [] ).forEach( function ( r ) {
				const saved = d.rows && d.rows[ r.title ];
				if ( saved ) {
					r.newName = saved.newName || '';
					r.newTitle = saved.newTitle || '';
					r.titleEdited = !!saved.titleEdited;
				}
			} );
			[ 'date', 'reason', 'parkReason' ].forEach( function ( k ) { if ( typeof d[ k ] === 'string' ) { shared[ k ] = d[ k ]; } } );
			if ( typeof d.sentence === 'boolean' ) { shared.sentence = d.sentence; }
			if ( typeof d.correction === 'boolean' ) { shared.correction = d.correction; }
			if ( d.source ) { Object.assign( shared.source, d.source ); }
		}

		function draftKey() { return park.value ? park.value.page : page.value; }

		watch( function () {
			return JSON.stringify( {
				rows: rows.value.concat( parkRow.value ? [ parkRow.value ] : [] ).map( function ( r ) {
					return [ r.title, r.newName, r.newTitle, r.titleEdited ];
				} ),
				shared: shared
			} );
		}, function () {
			if ( loading.value || stage.value === 'done' || stage.value === 'running' ) { return; }
			const saved = {};
			rows.value.concat( parkRow.value ? [ parkRow.value ] : [] ).forEach( function ( r ) {
				// A name filled in for correcting isn't a change until it's edited.
				if ( r.newName.trim() && ( r.newName.trim() !== r.name || r.titleEdited ) ) {
					saved[ r.title ] = { newName: r.newName, newTitle: r.newTitle, titleEdited: r.titleEdited };
				}
			} );
			writeDraft( draftKey(), Object.keys( saved ).length ? {
				rows: saved, correction: shared.correction, date: shared.date, reason: shared.reason, parkReason: shared.parkReason, sentence: shared.sentence,
				source: Object.assign( {}, shared.source )
			} : null );
		} );

		// What a rename of the park needs besides its attractions: the
		// articles whose lists name it, to refresh, and whether it has a photo
		// category, which keeps its name. Neither holds the dialog up.
		function aboutPark( title, seq ) {
			if ( catalogue.value ) {
				installations( 'Manufacturer', park.value.titles ).then( function ( list ) {
					if ( seq === openSeq ) { installs.value = list; }
				} );
				return;
			}
			backlinks( title, '0' ).then( function ( links ) {
				if ( seq === openSeq ) { parkLinkers.value = links.map( function ( l ) { return l.title; } ); }
			}, function () {} );
			const cat = 'Category:' + title;
			settle( api.get( { action: 'query', titles: cat, prop: 'categoryinfo', formatversion: 2 } ) ).then( function ( d ) {
				const pg = d.query && d.query.pages && d.query.pages[ 0 ];
				if ( seq === openSeq && pg && pg.categoryinfo && pg.categoryinfo.files ) { parkCategory.value = cat; }
			}, function () {} );
		}

		function open( payload ) {
			const seq = ++openSeq;
			isOpen.value = true;
			loading.value = true;
			fatal.value = '';
			stage.value = 'names';
			kind.value = WORDS[ payload.kind ] ? payload.kind : 'park';
			page.value = wt.titleKey( payload.page );
			park.value = null;
			parkText.value = '';
			parkRow.value = null;
			parkLinkers.value = [];
			parkCategory.value = '';
			installs.value = [];
			rows.value = [];
			siblings.value = [];
			showClosed.value = false;
			exists.value = {};
			leftover.value = [];
			finished = [];
			relabelling.value = false;
			frozen.value = null;
			frozenPark.value = null;
			frozenCats.value = null;
			parkError.value = '';
			Object.keys( steps ).forEach( function ( k ) { steps[ k ] = ''; } );
			Object.assign( shared, { correction: catalogue.value, date: '', reason: '', parkReason: '', sentence: true, parkLinks: true } );
			Object.assign( shared.source, { url: '', title: '', website: '', date: '' } );

			let own = null;
			const single = kind.value === 'attraction' || kind.value === 'product';
			const start = !single ? readOne( page.value ) : readOne( page.value ).then( function ( a ) {
				if ( !a ) { return null; }
				own = a;
				const info = wt.readAttraction( a.text, profile() );
				// A travelling attraction has no park page to update, and a
				// product with no manufacturer link no manufacturer page.
				return info.park ? readOne( info.park.target ) : { none: true };
			} );

			start.then( function ( p ) {
				if ( seq !== openSeq ) { return null; }
				if ( !single && !p ) { throw new Error( 'missing' ); }
				if ( single && !own ) { throw new Error( 'missing' ); }
				if ( p && !p.none ) {
					park.value = { page: p.title, name: wt.readParkName( p.text, p.title, profile() ),
						titles: [ p.title ].concat( p.redirects ) };
					parkText.value = p.text;
				}
				if ( single ) {
					rows.value = [ makeRow( own.title, own.text, '' ) ];
					if ( kind.value === 'product' ) {
						// Under its redirects too: "Kite Flyer" was linked bare.
						installations( 'Product', [ own.title ].concat( own.redirects ) ).then( function ( list ) {
							if ( seq === openSeq ) { installs.value = list; }
						} );
					}
				} else {
					parkRow.value = makeParkRow( p.title, p.text );
					aboutPark( p.title, seq );
				}
				if ( !park.value ) { return null; }
				return roster( park.value.titles ).then( function ( list ) {
					const status = {};
					list.forEach( function ( r ) { if ( r.page && !( r.page in status ) ) { status[ r.page ] = r.status || ''; } } );
					const titles = Object.keys( status );
					siblings.value = titles;
					if ( single ) { return null; }
					return contents( titles ).then( function ( texts ) {
						if ( seq !== openSeq ) { return; }
						rows.value = titles.map( function ( t ) { return makeRow( t, texts[ t ], status[ t ] ); } )
							.sort( function ( a, b ) {
								// A–Z as the park's tables sort, "The" aside.
								const ka = ( a.name || a.title ).replace( /^the\s+/i, '' ).toLowerCase();
								const kb = ( b.name || b.title ).replace( /^the\s+/i, '' ).toLowerCase();
								return ka < kb ? -1 : ka > kb ? 1 : 0;
							} );
					} );
				} );
			} ).then( function () {
				if ( seq !== openSeq ) { return; }
				// A correction starts from the name it has, to be put right.
				if ( catalogue.value ) {
					const first = kind.value === 'product' ? rows.value[ 0 ] : parkRow.value;
					if ( first && !first.blocked ) { first.newName = first.name; }
				}
				restore( draftKey() );
				loading.value = false;
			} ).catch( function ( e ) {
				if ( seq !== openSeq ) { return; }
				loading.value = false;
				fatal.value = e && e.message === 'missing' ?
					'Couldn’t read this page. Reload it and try again.' :
					'Something went wrong reading the ' + words.value.members + '. Check your connection and try again.';
			} );
		}

		// ── running ─────────────────────────────────────────────────────────

		// What each move and edit says: its own rename, or the park's.
		function summaryFor( p ) {
			if ( p.kind === 'relink' ) {
				return ( shared.correction ? 'Corrected the ' + words.value.head + '’s name to ' : 'The park is now ' ) + frozenPark.value.newName + ', with Rename';
			}
			return correctedOr( 'Renamed ', p ) + ', with Rename';
		}

		// "Renamed A to B", or what a correction changed: the name, or only
		// the title.
		function correctedOr( verb, p ) {
			if ( !shared.correction ) { return verb + p.oldName + ' to ' + p.newName; }
			return ( p.oldName === p.newName ? 'Corrected the page title from ' : 'Corrected the name from ' ) +
				fromLabel( p ) + ' to ' + toLabel( p );
		}

		function moveOne( p ) {
			if ( p.to === p.row.title ) { return Promise.resolve(); }
			return withRetry( function () {
				return tagged( {
					action: 'move', from: p.row.title, to: p.to, movetalk: 1, formatversion: 2,
					reason: summaryFor( p )
				} ).then( function ( params ) { return settle( api.postWithToken( 'csrf', params ) ); } );
			}, function ( waiting ) { p.row.state = waiting ? 'waiting' : 'working'; } );
		}

		function editOne( p ) {
			const opts = options( p.row );
			const ctx = catalogue.value ? catContext() : null;
			const recats = !!ctx && wt.recategorise( p.result.text || p.row.text, ctx ).changes.length > 0;
			if ( p.kind === 'relink' && ( !opts.park || ( !p.result.park && !p.result.lead ) ) && !recats ) { return Promise.resolve(); }
			// A correction whose article was right already: only the title moves.
			if ( p.kind === 'rename' && shared.correction && p.result.text === p.row.text && !recats ) { return Promise.resolve(); }
			return withRetry( function () {
				return settle( api.edit( p.to, function ( rev ) {
					// Worked out again from what's saved now, not what was read.
					const r = p.kind === 'relink' ? ( opts.park ? wt.relinkArticle( rev.content, opts.park, opts.profile ) : { text: rev.content } ) :
						wt.renameArticle( rev.content, opts );
					if ( r.error ) { return Promise.reject( new Error( 'unreadable' ) ); }
					return {
						// A product's own categories, "Products manufactured by …".
						text: ctx ? wt.recategorise( r.text, ctx ).text : r.text,
						summary: summaryFor( p ),
						watchlist: 'nochange',
						assert: 'user',
					tags: runTag || undefined
					};
				} ) );
			}, function ( waiting ) { p.row.state = waiting ? 'waiting' : 'working'; } );
		}

		function parkSummary( done ) {
			const renamed = done.filter( function ( p ) { return p.kind === 'rename'; } );
			const each = renamed.map( function ( p ) { return fromLabel( p ) + ' → ' + toLabel( p ); } ).join( ', ' );
			const moved = done.some( function ( p ) { return p.kind === 'relink' && p.to !== p.row.title; } );
			const own = frozenPark.value ? correctedOr( 'Renamed ', frozenPark.value ) : '';
			const join = function ( tables ) {
				return ( own && tables ? own + '; ' + tables : own || tables.charAt( 0 ).toUpperCase() + tables.slice( 1 ) ) + ', with Rename';
			};
			const s = join( each ? 'new names in the tables: ' + each : moved ? 'new titles in the tables' :
				parkPlan.value.links.length ? 'links and categories use the new names' : '' );
			return s.length <= 400 ? s : join( 'new names for ' + renamed.length + ' ' + words.value.members + ' in the tables' );
		}

		// The park page, once: its own rename first, then its tables.
		function editPark( done ) {
			if ( !park.value ) { return Promise.resolve(); }
			const own = frozenPark.value;
			const renames = tableRenames( done );
			if ( !own && ( !renames.length || !parkPlan.value.changes.length ) && !parkPlan.value.links.length ) { return Promise.resolve(); }
			const opts = own ? parkOptions() : null;
			steps.park = 'working';
			return withRetry( function () {
				return settle( api.edit( own ? own.to : park.value.page, function ( rev ) {
					let text = rev.content;
					if ( opts ) {
						const r = wt.renamePark( text, opts );
						if ( r.error ) { return Promise.reject( new Error( 'unreadable' ) ); }
						text = r.text;
					}
					return {
						text: headExtras( wt.renameRows( text, renames ).text ).text,
						summary: parkSummary( done ),
						watchlist: 'nochange',
						assert: 'user',
					tags: runTag || undefined
					};
				} ) );
			}, function ( waiting ) { steps.park = waiting ? 'waiting' : 'working'; } ).then( function () {
				steps.park = 'done';
			}, function ( err ) {
				steps.park = 'failed';
				parkError.value = errorText( err, 'edit the park page' );
			} );
		}

		// Each category named after an old title moves to the new name, and
		// its own text follows: {{product category}}'s manufacturer and
		// article, and its parent when that moved too. Its pages join the new
		// one when they're refreshed, next.
		function moveCategories() {
			const list = catMoves.value;
			if ( !list.length ) { return Promise.resolve(); }
			const ctx = catContext();
			steps.cats = 'working';
			const unchanged = function ( err ) {
				return !!err && ( err.message === 'nochange' || ( !!err.code && err.code.message === 'nochange' ) );
			};
			return list.reduce( function ( chain, c ) {
				return chain.then( function () {
					c.state = 'working';
					return withRetry( function () {
						return tagged( {
							action: 'move', from: c.from, to: c.to, movetalk: 1, formatversion: 2, reason: c.reason
						} ).then( function ( params ) { return settle( api.postWithToken( 'csrf', params ) ); } );
					}, function ( waiting ) { c.state = waiting ? 'waiting' : 'working'; } ).then( function () {
						return withRetry( function () {
							return settle( api.edit( c.to, function ( rev ) {
								const r = wt.recategorise( rev.content, ctx );
								if ( !r.changes.length ) { return Promise.reject( new Error( 'nochange' ) ); }
								return { text: r.text, summary: c.reason, watchlist: 'nochange', assert: 'user',
					tags: runTag || undefined };
							} ) );
						} ).catch( function ( err ) {
							if ( !unchanged( err ) ) { throw err; }
						} ).then( function () { c.state = 'done'; }, function ( err ) {
							c.state = 'failed';
							c.error = 'Moved, but ' + errorText( err, 'edit it' ).replace( /^C/, 'c' );
						} );
					}, function ( err ) {
						c.state = 'failed';
						c.error = errorText( err, 'move it' );
					} );
				} );
			}, Promise.resolve() ).then( function () {
				steps.cats = list.some( function ( c ) { return c.state === 'failed'; } ) ? 'failed' : 'done';
			} );
		}

		// What's still in a category under its old name: a page tagged by
		// hand, which a refresh doesn't move.
		function members( title ) {
			const out = [];
			const more = function ( cont ) {
				return settle( api.get( Object.assign( {
					action: 'query', list: 'categorymembers', cmtitle: title, cmlimit: 'max',
					cmnamespace: MEMBER_NS, formatversion: 2
				}, cont || {} ) ) ).then( function ( d ) {
					Array.prototype.push.apply( out, ( d.query && d.query.categorymembers ) || [] );
					return d.continue ? more( d.continue ) : out;
				} );
			};
			return more();
		}

		// Past the wiki's limit a purge still succeeds, but leaves out the
		// links update and only warns: those pages are tried again.
		function purgeChunk( chunk, tries ) {
			return withRetry( function () {
				return settle( api.post( { action: 'purge', titles: chunk.join( '|' ), forcelinkupdate: 1, formatversion: 2 } ) );
			}, function ( waiting ) { steps.purge = waiting ? 'waiting' : 'working'; } ).then( function ( d ) {
				const missed = ( ( d && d.purge ) || [] ).filter( function ( pg ) {
					return !pg.missing && !pg.invalid && !pg.linkupdate;
				} ).map( function ( pg ) { return pg.title; } );
				if ( !missed.length ) { return; }
				if ( tries >= RATE_RETRIES ) { throw new Error( 'ratelimited' ); }
				steps.purge = 'waiting';
				return wait( RATE_WAIT_MS ).then( function () {
					steps.purge = 'working';
					return purgeChunk( missed, tries + 1 );
				} );
			} );
		}

		function purge( titles ) {
			if ( !titles.length ) { return Promise.resolve(); }
			steps.purge = 'working';
			let bad = false;
			return chunks( titles, PURGE_CHUNK ).reduce( function ( chain, chunk ) {
				return chain.then( function () {
					return purgeChunk( chunk, 0 ).catch( function () { bad = true; } );
				} );
			}, Promise.resolve() ).then( function () { steps.purge = bad ? 'failed' : 'done'; } );
		}

		// What still links an old title in its own wikitext, for the person
		// to read. A navplate's link isn't in any wikitext, so isn't listed.
		// A closed attraction's link to the park is left out: it says what the
		// park was called while it was there.
		function check( done ) {
			steps.check = 'working';
			const own = frozenPark.value;
			const ownMoved = own && own.row.state === 'done' && own.to !== own.row.title ?
				{ from: own.row.title, to: own.to, oldName: own.oldName, name: own.newName } : null;
			finished = ( ownMoved ? [ ownMoved ] : [] ).concat( done.filter( function ( p ) { return p.to !== p.row.title; } )
				.map( function ( p ) { return { from: p.row.title, to: p.to, oldName: p.oldName, name: p.newName }; } ) );
			const closed = {};
			rows.value.forEach( function ( r ) { if ( r.closed ) { closed[ r.title ] = true; } } );
			const texts = {};
			const cats = catalogue.value ? catContext() : null;
			const read = function ( list ) {
				const titles = list.map( function ( l ) { return l.title; } )
					.filter( function ( t ) { return !( t in texts ); } );
				return contents( titles ).then( function ( got ) { Object.assign( texts, got ); } );
			};
			const lookups = finished.map( function ( f ) { return function () { return backlinks( f.from ); }; } )
				.concat( ( cats ? cats.cats : [] ).map( function ( c ) { return function () { return members( c.from ); }; } ) );
			return lookups.reduce( function ( chain, look ) {
				return chain.then( function () { return look().then( read ); } );
			}, Promise.resolve() ).then( function () {
				leftover.value = Object.keys( texts ).sort().map( function ( t ) {
					const renames = ownMoved && closed[ t ] && !shared.correction ? finished.slice( 1 ) : finished;
					// Shown once per link, as it will be written.
					const seen = {};
					const relabelled = wt.relabel( texts[ t ], renames );
					const all = relabelled.changes.concat( cats ? wt.recategorise( relabelled.text, cats ).changes : [] );
					const changes = all.filter( function ( c ) {
						if ( seen[ c.before ] ) { return false; }
						seen[ c.before ] = true;
						return true;
					} );
					return reactive( { title: t, renames: renames, cats: cats, changes: changes, state: '', error: '' } );
				} ).filter( function ( l ) { return l.changes.length; } );
				steps.check = leftover.value.length ? 'warn' : 'done';
			}, function () {
				steps.check = 'failed';
			} );
		}

		// The person's call, page by page: the links on it show the new names.
		function relabelPages( list ) {
			const todo = list.filter( function ( l ) { return !l.state; } );
			relabelling.value = true;
			return todo.reduce( function ( chain, l ) {
				return chain.then( function () {
					l.state = 'working';
					return withRetry( function () {
						return settle( api.edit( l.title, function ( rev ) {
							const text = wt.relabel( rev.content, l.renames ).text;
							return {
								text: l.cats ? wt.recategorise( text, l.cats ).text : text,
								summary: ( l.cats ? 'Links and categories use the corrected names' : shared.correction ?
									'Links to corrected pages show their right names' :
									'Links to renamed pages show their new names' ) + ', with Rename',
								minor: true,
								watchlist: 'nochange',
								assert: 'user',
					tags: runTag || undefined
							};
						} ) );
					}, function ( waiting ) { l.state = waiting ? 'waiting' : 'working'; } ).then( function () {
						l.state = 'done';
					}, function ( err ) {
						l.state = 'failed';
						l.error = errorText( err, 'edit it' );
					} );
				} );
			}, Promise.resolve() ).then( function () {
				relabelling.value = false;
				// Their navplates and the park's lists don't change: no purge.
			} );
		}

		function renameAll( list ) {
			const done = [];
			return list.reduce( function ( chain, p ) {
				return chain.then( function () {
					p.row.state = 'working';
					return moveOne( p ).then( function () {
						return editOne( p ).then( function () {
							p.row.state = 'done';
						}, function ( err ) {
							// Moved but not edited: the table still follows
							// it, since the title has changed either way.
							p.row.state = 'failed';
							p.row.error = 'Moved, but ' + errorText( err, 'edit it' ).replace( /^C/, 'c' );
						} ).then( function () { done.push( p ); } );
					}, function ( err ) {
						p.row.state = 'failed';
						p.row.error = errorText( err, 'move it' );
					} );
				} );
			}, Promise.resolve() ).then( function () { return done; } );
		}

		function run() {
			tagParam().then( function ( t ) {
				runTag = t;
				go();
			} );
		}

		function go() {
			frozen.value = livePlans.value.slice();
			frozenPark.value = parkMove.value;
			frozenCats.value = catPlan.value.slice();
			const list = frozen.value;
			const own = frozenPark.value;
			const titles = purgeTitles.value.slice();
			stage.value = 'running';
			let start = Promise.resolve( true );
			if ( own ) {
				// Everything else links the park's new title, so it moves first,
				// and nothing else runs if it can't.
				own.row.state = 'working';
				start = moveOne( own ).then( function () {
					own.row.state = 'done';
					return true;
				}, function ( err ) {
					own.row.state = 'failed';
					own.row.error = errorText( err, 'move it' );
					list.forEach( function ( p ) { p.row.state = 'skipped'; } );
					[ 'park', 'cats', 'purge', 'check' ].forEach( function ( k ) { steps[ k ] = 'skipped'; } );
					return false;
				} );
			}
			start.then( function ( go ) {
				if ( !go ) { return null; }
				return renameAll( list ).then( function ( done ) {
					// Categories before the purge: an attraction joins
					// Category:<product> only if that page exists by then.
					return moveCategories().then( function () {
						return editPark( done );
					} ).then( function () {
						return purge( titles );
					} ).then( function () {
						return wait( SETTLE_MS );
					} ).then( function () {
						return check( done );
					} );
				} );
			} ).then( function () {
				stage.value = 'done';
				if ( !failed.value ) { writeDraft( draftKey(), null ); }
			} );
		}

		// ── display ─────────────────────────────────────────────────────────

		const STATE_TEXT = { working: 'Working…', waiting: 'Waiting for the wiki’s limit…', done: 'Done', failed: 'Failed', warn: 'See below',
			skipped: 'Not done' };

		function stateText( state, error ) {
			if ( state === 'failed' && error ) { return error; }
			return STATE_TEXT[ state ] || '';
		}

		function stateClass( state ) {
			return state ? 'rn-state--' + state : '';
		}

		function plain( s ) {
			return wt.plain( String( s || '' ).replace( /<ref\b[\s\S]*?<\/ref\s*>|<ref\b[^>]*\/>/gi, '' ) );
		}

		function shorten( s ) {
			return s.length > 220 ? s.slice( 0, 220 ).replace( /\s+\S*$/, '' ) + ' …' : s;
		}

		function pageUrl( title ) { return mw.util.getUrl( title ); }
		function editUrl( title ) { return mw.util.getUrl( title, { action: 'edit' } ); }

		function close() {
			if ( stage.value === 'running' ) { return; }
			openSeq++;
			clearTimeout( existsTimer );
			isOpen.value = false;
			if ( stage.value === 'done' ) {
				const to = destination();
				if ( to ) {
					window.location.href = mw.util.getUrl( to );
				} else {
					window.location.reload();
				}
			}
		}

		function onPrimary() {
			if ( stage.value === 'names' ) {
				if ( ready.value ) { stage.value = 'review'; }
				return;
			}
			if ( stage.value === 'review' ) {
				run();
				return;
			}
			if ( stage.value === 'done' ) { close(); }
		}

		function onDefault() {
			if ( stage.value === 'review' ) {
				stage.value = 'names';
				return;
			}
			close();
		}

		function onToggle( value ) {
			if ( !value ) { close(); }
		}

		return {
			MANY,
			isOpen, loading, fatal, page, kind, stage, park, rows, visibleRows, closedCount, showClosed,
			parkRow, parkText, parkNamed, parkCategory, requalified, requalifyTaken, requalifyTo,
			summaryText, oldLabel, fromLabel, toLabel,
			catalogue, words, showsTitle, catPlan, catMoves,
			shared, dateProblem, dateText, sourceError, sentencePreview, parkSentencePreview, oldParkTitles,
			named, plans, renamePlans, relinkPlans, renameCount, actionCount, parkMove, parkPlan, parkState,
			relinkState, relinkText, doneText, purgeTitles, steps, parkError, leftover, relabelling, failed,
			primaryAction, defaultAction,
			isNamed, rowTitle, rowProblem, titleLine, editTitle,
			stateText, stateClass, plain, shorten, pageUrl, editUrl,
			relabelPages, open, onPrimary, onDefault, onToggle
		};
	}
} );
</script>
