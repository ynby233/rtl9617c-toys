// SPDX-License-Identifier: GPL-2.0-or-later
'use strict';
'require baseclass';
'require rpc';
'require view.status.include.10_system as systemInclude';

var callHardwareStatus = rpc.declare({
	object: 'luci.rtl9617c-system',
	method: 'status',
	expect: { '': {} },
	reject: true
});

function formatTemperature(hardware) {
	if (hardware && hardware.temperature_error)
		return _('Temperature read error');

	if (!hardware || hardware.temperature_mC == null)
		return _('Temperature unavailable');

	var tempMc = Number(hardware.temperature_mC);
	if (!isFinite(tempMc))
		return _('Temperature unavailable');

	return (tempMc / 1000).toFixed(1) + '°C';
}

if (systemInclude && !systemInclude.__rtl9617cPatched &&
	typeof(systemInclude.load) === 'function' &&
	typeof(systemInclude.render) === 'function') {
	var origLoad = systemInclude.load;
	var origRender = systemInclude.render;

	systemInclude.__rtl9617cPatched = true;

	systemInclude.load = function() {
		return Promise.all([
			origLoad.call(this),
			callHardwareStatus().catch(function(error) {
				return { temperature_error: (error && error.message) || 'RPC error' };
			})
		]).then(function(results) {
			return {
				__rtl9617cWrapper: true,
				orig: results[0],
				hardware: results[1]
			};
		});
	};

	systemInclude.render = function(data) {
		var wrapped = (data && data.__rtl9617cWrapper === true);
		var origData = wrapped ? data.orig : data;
		var hardware = wrapped ? data.hardware : null;
		var table = origRender.call(this, origData);

		if (table && typeof(table.querySelectorAll) === 'function') {
			var tempLabel = _('Temperature');
			var archLabel = _('Architecture');
			var targetLabel = _('Target Platform');
			var rows = table.querySelectorAll('tr, .tr');
			var targetRow = null;
			var hasTemp = false;

			for (var i = 0; i < rows.length; i++) {
				var cells = rows[i].querySelectorAll('td, .td');
				if (cells.length < 2)
					continue;

				var key = cells[0].textContent.trim();
				var val = cells[1].textContent || '';

				if (key === tempLabel || ((key === archLabel || key === targetLabel) && /°C/.test(val))) {
					hasTemp = true;
					break;
				}
				if (key === targetLabel && !targetRow)
					targetRow = rows[i];
			}

			if (!hasTemp && targetRow && targetRow.parentNode) {
				var tempRow = E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td left', 'width': '33%' }, [ tempLabel ]),
					E('td', { 'class': 'td left' }, [ formatTemperature(hardware) ])
				]);
				targetRow.parentNode.insertBefore(tempRow, targetRow);
			}
		}

		return table;
	};
}

return baseclass.extend({
	title: '',
	render: function() {
		return null;
	}
});
