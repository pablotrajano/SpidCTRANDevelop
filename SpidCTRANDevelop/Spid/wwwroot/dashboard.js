// dashboard.js — Chart.js interop helpers for the Spid Dashboard

const _charts = {};

function calcularEscalaY(maxVal) {
    if (!maxVal || maxVal <= 0) {
        return { max: 5, stepSize: 1 };
    }

    let stepSize;
    if (maxVal <= 8) stepSize = 1;
    else if (maxVal <= 18) stepSize = 2;
    else if (maxVal <= 55) stepSize = 5;
    else if (maxVal <= 110) stepSize = 10;
    else if (maxVal <= 220) stepSize = 20;
    else stepSize = 50;

    // Próximo múltiplo de stepSize estritamente maior que maxVal
    // Garante folga constante entre 1 e 1 degrau acima do pico (sem cortar bolinha e sem espaço vazio exagerado)
    const max = (Math.floor(maxVal / stepSize) + 1) * stepSize;
    return { max, stepSize };
}

window.renderDashboardChart = function (canvasId, labels, datasets, mesSelecionado, apenasCanceladas = false) {
    // Destroy previous instance if it exists
    if (_charts[canvasId]) {
        if (_charts[canvasId].$hoverRafId) {
            cancelAnimationFrame(_charts[canvasId].$hoverRafId);
        }
        _charts[canvasId].destroy();
        delete _charts[canvasId];
    }

    const ctx = document.getElementById(canvasId);
    if (!ctx) return;

    // Mapa fixo de cores por operadora (com fallback determinístico pelo nome)
    const fallbackPalette = ['#1a73e8', '#9c27b0', '#00bcd4', '#e11d48', '#607d8b'];

    function getOperatorColor(label) {
        const n = (label || '').trim().toLowerCase();
        if (n.includes('uber')) return '#111827';                         // Preto
        if (n.includes('99') || n.includes('novenove')) return '#eab308'; // Amarelo
        if (n.includes('wappa') || n.includes('stuo')) return '#16a34a';  // Verde
        if (n.includes('vip') || n.includes('vs')) return '#f97316';      // Laranja

        let hash = 0;
        for (let c = 0; c < n.length; c++) {
            hash = ((hash << 5) - hash) + n.charCodeAt(c);
            hash |= 0;
        }
        return fallbackPalette[Math.abs(hash) % fallbackPalette.length];
    }

    const styledDatasets = datasets.map((ds) => {
        const color = getOperatorColor(ds.label);
        return {
            label: ds.label,
            data: ds.data,
            borderColor: color,
            backgroundColor: color + '22',
            pointBackgroundColor: color,
            pointRadius: (ctx) => (ctx.raw > 0 ? 4 : 0),
            pointHoverRadius: (ctx) => (ctx.raw > 0 ? 6 : 0),
            pointHitRadius: (ctx) => (ctx.raw > 0 ? 10 : 0),
            borderWidth: 2,
            tension: 0.3,
            cubicInterpolationMode: 'monotone',
            fill: false
        };
    });

    const maxValor = datasets.reduce(
        (max, ds) => Math.max(max, ...(ds.data || [0])),
        0
    );
    const escalaY = calcularEscalaY(maxValor);

    // Formata o mês para duas casas
    const padMonth = mesSelecionado ? String(mesSelecionado).padStart(2, '0') : '';

    // Plugin: linhas guias (vertical + horizontal) e selos dinâmicos nos eixos X e Y
    const accentColor = apenasCanceladas ? '#dc2626' : '#1a73e8';
    const guideColor = apenasCanceladas ? 'rgba(220, 38, 38, 0.35)' : 'rgba(26, 115, 232, 0.35)';

    function drawAxisPill(c, text, pillX, pillY, pillW, pillH, bgColor) {
        const radius = 6;
        c.beginPath();
        c.moveTo(pillX + radius, pillY);
        c.lineTo(pillX + pillW - radius, pillY);
        c.quadraticCurveTo(pillX + pillW, pillY, pillX + pillW, pillY + radius);
        c.lineTo(pillX + pillW, pillY + pillH - radius);
        c.quadraticCurveTo(pillX + pillW, pillY + pillH, pillX + pillW - radius, pillY + pillH);
        c.lineTo(pillX + radius, pillY + pillH);
        c.quadraticCurveTo(pillX, pillY + pillH, pillX, pillY + pillH - radius);
        c.lineTo(pillX, pillY + radius);
        c.quadraticCurveTo(pillX, pillY, pillX + radius, pillY);
        c.closePath();

        c.fillStyle = bgColor;
        c.fill();

        c.textAlign = 'center';
        c.textBaseline = 'middle';

        if (Array.isArray(text)) {
            const lineH = 12;
            const startY = pillY + pillH / 2 - ((text.length - 1) * lineH) / 2 + 0.5;
            text.forEach((item, i) => {
                c.font = item.font;
                c.fillStyle = item.color;
                c.fillText(item.label, pillX + pillW / 2, startY + i * lineH);
            });
            return;
        }

        c.fillStyle = '#ffffff';
        c.fillText(text, pillX + pillW / 2, pillY + pillH / 2 + 0.5);
    }

    const axesHoverHighlightPlugin = {
        id: 'axesHoverHighlight',
        afterEvent(chart, args) {
            const event = args.event;
            const area = chart.chartArea;
            if (!event || !area) return;

            let nextXIndex = null;
            let nextXStep = null;
            let nextLineX = null;
            let nextYValue = null;
            let nextHoveringPoint = false;
            let nextActiveDayIndex = null;

            const xScale = chart.scales.x;
            const yScale = chart.scales.y;

            if (
                event.type !== 'mouseout' &&
                event.x >= area.left &&
                event.x <= area.right &&
                event.y >= area.top &&
                event.y <= area.bottom
            ) {
                const rawIdx = xScale.getValueForPixel(event.x);
                if (rawIdx !== undefined && rawIdx !== null && !Number.isNaN(rawIdx)) {
                    nextXIndex = Math.max(0, Math.min(labels.length - 1, Math.round(rawIdx)));
                }

                const rawY = yScale.getValueForPixel(event.y);
                if (rawY !== undefined && rawY !== null && !Number.isNaN(rawY)) {
                    const minY = Math.ceil(yScale.min ?? 0);
                    const maxY = Math.floor(yScale.max ?? 0);
                    nextYValue = Math.max(minY, Math.min(maxY, Math.round(rawY)));
                }

                // Verifica se o cursor está sobre alguma bolinha visível de viagem (> 0)
                const activeEls = chart.getActiveElements() || [];
                const hitEl = activeEls.find(
                    (el) =>
                        chart.isDatasetVisible(el.datasetIndex) &&
                        Number(chart.data.datasets[el.datasetIndex]?.data?.[el.index] ?? 0) > 0
                );
                if (hitEl) {
                    nextHoveringPoint = true;
                    nextActiveDayIndex = hitEl.index;
                }

                // Microsaltos horizontais no eixo X proporcionais ao salto inteiro em pixels do eixo Y,
                // subdividindo exatamente cada coluna de dia para coincidir com o centro das bolinhas
                if (nextXIndex !== null && labels.length > 0) {
                    const xOrigin = xScale.getPixelForValue(0);
                    const colStep = labels.length > 1
                        ? Math.abs(xScale.getPixelForValue(1) - xOrigin)
                        : (area.right - area.left);
                    const yStepPx = Math.abs(yScale.getPixelForValue(0) - yScale.getPixelForValue(1));
                    const subDivs = (yStepPx > 0.5 && colStep > 0)
                        ? Math.max(1, Math.round(colStep / yStepPx))
                        : 1;
                    const microStepX = colStep / subDivs;
                    nextXStep = microStepX > 0 ? Math.round((event.x - xOrigin) / microStepX) : 0;
                    nextLineX = Math.max(area.left, Math.min(area.right, xOrigin + nextXStep * microStepX));
                }
            }

            if (
                chart.$hoveredXIndex !== nextXIndex ||
                chart.$hoveredXStep !== nextXStep ||
                chart.$hoveredYValue !== nextYValue ||
                chart.$isHoveringPoint !== nextHoveringPoint ||
                chart.$activeDayIndex !== nextActiveDayIndex
            ) {
                chart.$hoveredXIndex = nextXIndex;
                chart.$hoveredXStep = nextXStep;
                chart.$hoveredYValue = nextYValue;
                chart.$isHoveringPoint = nextHoveringPoint;
                chart.$activeDayIndex = nextActiveDayIndex;

                if (nextXIndex === null && nextYValue === null) {
                    if (chart.$hoverRafId) {
                        cancelAnimationFrame(chart.$hoverRafId);
                        chart.$hoverRafId = null;
                    }
                    chart.$displayLineX = null;
                    chart.$displayY = null;
                    chart.$targetLineX = null;
                    chart.$targetY = null;
                    args.changed = true;
                    return;
                }

                const targetLineX = nextLineX;
                const targetY = nextYValue !== null ? yScale.getPixelForValue(nextYValue) : null;

                if (chart.$displayLineX === null || chart.$displayLineX === undefined) chart.$displayLineX = targetLineX;
                if (chart.$displayY === null || chart.$displayY === undefined) chart.$displayY = targetY;

                chart.$targetLineX = targetLineX;
                chart.$targetY = targetY;

                if (!chart.$hoverRafId) {
                    const ease = 0.5;
                    const stepAnim = () => {
                        if (!_charts[canvasId] || chart.$targetLineX === null || chart.$targetY === null) {
                            chart.$hoverRafId = null;
                            return;
                        }

                        const dx = chart.$targetLineX - chart.$displayLineX;
                        const dy = chart.$targetY - chart.$displayY;

                        if (Math.abs(dx) < 0.5 && Math.abs(dy) < 0.5) {
                            chart.$displayLineX = chart.$targetLineX;
                            chart.$displayY = chart.$targetY;
                            chart.$hoverRafId = null;
                            chart.draw();
                            return;
                        }

                        chart.$displayLineX += dx * ease;
                        chart.$displayY += dy * ease;
                        chart.draw();
                        chart.$hoverRafId = requestAnimationFrame(stepAnim);
                    };
                    chart.$hoverRafId = requestAnimationFrame(stepAnim);
                }

                args.changed = true;
            }
        },
        beforeDatasetsDraw(chart) {
            const idx = chart.$hoveredXIndex;
            const lineX = chart.$displayLineX;
            const yPos = chart.$displayY;
            if ((idx === null || idx === undefined) && (yPos === null || yPos === undefined)) return;

            const area = chart.chartArea;
            if (!area) return;

            const xScale = chart.scales.x;
            const c = chart.ctx;
            c.save();

            // Faixa vertical translúcida exibida apenas quando o mouse está sobre uma bolinha de viagem
            if (chart.$isHoveringPoint && chart.$activeDayIndex !== null && chart.$activeDayIndex !== undefined) {
                const activeDayX = xScale.getPixelForValue(chart.$activeDayIndex);
                const colStep = labels.length > 1
                    ? Math.abs(xScale.getPixelForValue(1) - xScale.getPixelForValue(0))
                    : (area.right - area.left);
                const bandLeft = Math.max(area.left, activeDayX - colStep / 2);
                const bandRight = Math.min(area.right, activeDayX + colStep / 2);
                const bandW = Math.max(0, bandRight - bandLeft);

                c.fillStyle = apenasCanceladas
                    ? 'rgba(220, 38, 38, 0.075)'
                    : 'rgba(26, 115, 232, 0.075)';
                c.fillRect(bandLeft, area.top, bandW, area.bottom - area.top);
            }

            // Linha vertical tracejada acompanhando o cursor em microsaltos equivalentes ao eixo Y
            if (lineX !== null && lineX !== undefined) {
                c.setLineDash([4, 4]);
                c.strokeStyle = guideColor;
                c.lineWidth = 1.5;
                c.beginPath();
                c.moveTo(lineX, area.top);
                c.lineTo(lineX, area.bottom);
                c.stroke();
            }

            // Linha horizontal guia travada no inteiro (eixo Y)
            if (yPos !== null && yPos !== undefined) {
                c.setLineDash([4, 4]);
                c.strokeStyle = guideColor;
                c.lineWidth = 1.5;
                c.beginPath();
                c.moveTo(area.left, yPos);
                c.lineTo(area.right, yPos);
                c.stroke();
            }

            c.restore();
        },
        afterDatasetsDraw(chart) {
            const idx = chart.$hoveredXIndex;
            const yVal = chart.$hoveredYValue;
            const yPos = chart.$displayY;
            if ((idx === null || idx === undefined) && (yVal === null || yVal === undefined)) return;

            const xScale = chart.scales.x;
            const area = chart.chartArea;
            if (!xScale || !area) return;

            const c = chart.ctx;
            c.save();
            const pillH = 20;

            // 1. Selo estacionário da data (dd/mm) no eixo X + Total do dia no topo (2 linhas)
            if (idx !== null && idx !== undefined && labels[idx] !== undefined) {
                const dayX = xScale.getPixelForValue(idx);
                const day = String(labels[idx]).padStart(2, '0');
                const dateText = padMonth ? `${day}/${padMonth}` : day;

                c.font = '600 11px system-ui, -apple-system, sans-serif';
                const pillW = c.measureText(dateText).width + 14;
                const pillX = Math.max(4, Math.min(chart.width - pillW - 4, dayX - pillW / 2));
                const pillY = area.bottom + 3;

                drawAxisPill(c, dateText, pillX, pillY, pillW, pillH, accentColor);

                // Total de viagens do dia (considerando apenas empresas visíveis) no topo da coluna
                let totalDia = 0;
                chart.data.datasets.forEach((ds, dsIdx) => {
                    if (chart.isDatasetVisible(dsIdx) && Array.isArray(ds.data)) {
                        totalDia += Number(ds.data[idx] ?? 0);
                    }
                });

                const totalLabel = 'total';
                const totalValue = String(totalDia);
                const labelFont = '500 9.5px system-ui, -apple-system, sans-serif';
                const valueFont = '700 11.5px system-ui, -apple-system, sans-serif';

                c.font = labelFont;
                const labelW = c.measureText(totalLabel).width;
                c.font = valueFont;
                const valueW = c.measureText(totalValue).width;

                const totalW = Math.max(40, Math.max(labelW, valueW) + 14);
                const totalH = 31;
                const totalX = Math.max(4, Math.min(chart.width - totalW - 4, dayX - totalW / 2));
                const totalY = Math.max(2, area.top - totalH - 4);

                drawAxisPill(
                    c,
                    [
                        { label: totalLabel, font: labelFont, color: 'rgba(255, 255, 255, 0.9)' },
                        { label: totalValue, font: valueFont, color: '#ffffff' }
                    ],
                    totalX,
                    totalY,
                    totalW,
                    totalH,
                    accentColor
                );
            }

            // 2. Selo destacado da quantidade de viagens no eixo Y
            if (yVal !== null && yVal !== undefined && yPos !== null && yPos !== undefined) {
                c.font = '600 11px system-ui, -apple-system, sans-serif';
                const yText = String(yVal);
                const pillW = Math.max(26, c.measureText(yText).width + 12);
                const pillX = Math.max(2, area.left - pillW - 5);
                const pillY = Math.max(2, Math.min(chart.height - pillH - 2, yPos - pillH / 2));

                drawAxisPill(c, yText, pillX, pillY, pillW, pillH, accentColor);
            }

            c.restore();
        }
    };

    // Plugin: desenha bolinha dividida em fatias quando 2+ empresas empatam no mesmo dia e quantidade (> 0)
    const splitTiePointsPlugin = {
        id: 'splitTiePoints',
        afterDatasetsDraw(chart) {
            const visibleDatasets = [];
            chart.data.datasets.forEach((ds, dsIndex) => {
                if (chart.isDatasetVisible(dsIndex)) {
                    const meta = chart.getDatasetMeta(dsIndex);
                    if (meta && !meta.hidden) {
                        visibleDatasets.push({ ds, dsIndex, meta });
                    }
                }
            });

            if (visibleDatasets.length < 2) return;

            const activeSet = new Set(
                (chart.getActiveElements() || []).map((el) => `${el.datasetIndex}:${el.index}`)
            );

            const c = chart.ctx;
            c.save();

            for (let dayIdx = 0; dayIdx < labels.length; dayIdx++) {
                // Agrupa empresas visíveis com o mesmo valor (> 0) neste dia
                const groupsByValue = new Map();
                for (const item of visibleDatasets) {
                    const val = item.ds.data[dayIdx];
                    if (val > 0) {
                        if (!groupsByValue.has(val)) groupsByValue.set(val, []);
                        groupsByValue.get(val).push(item);
                    }
                }

                for (const group of groupsByValue.values()) {
                    if (group.length < 2) continue;

                    const pt = group[0].meta.data[dayIdx];
                    if (!pt) continue;

                    const { x, y } = pt.getProps(['x', 'y'], false);
                    const isHovered = group.some((g) => activeSet.has(`${g.dsIndex}:${dayIdx}`));
                    const r = isHovered ? 6.5 : 5;
                    const count = group.length;
                    const step = (Math.PI * 2) / count;
                    const startBase = -Math.PI / 2;

                    // Halo branco externo para separar das linhas
                    c.beginPath();
                    c.arc(x, y, r + 1.2, 0, Math.PI * 2);
                    c.fillStyle = '#ffffff';
                    c.fill();

                    // Fatias coloridas (1 por empresa empatada)
                    for (let k = 0; k < count; k++) {
                        const a0 = startBase + k * step;
                        const a1 = a0 + step;
                        c.beginPath();
                        c.moveTo(x, y);
                        c.arc(x, y, r, a0, a1);
                        c.closePath();
                        c.fillStyle = group[k].ds.borderColor;
                        c.fill();
                    }

                    // Linhas divisórias finas em branco entre as fatias
                    c.strokeStyle = '#ffffff';
                    c.lineWidth = 1;
                    for (let k = 0; k < count; k++) {
                        const angle = startBase + k * step;
                        c.beginPath();
                        c.moveTo(x, y);
                        c.lineTo(x + Math.cos(angle) * r, y + Math.sin(angle) * r);
                        c.stroke();
                    }
                }
            }

            c.restore();
        }
    };

    const syncLegendAlignmentPlugin = {
        id: 'syncLegendAlignment',
        afterLayout(chart) {
            const legendEl = document.getElementById(canvasId + 'Legend');
            if (!legendEl || !chart.chartArea) return;
            const leftPad = Math.max(0, Math.round(chart.chartArea.left));
            const rightPad = Math.max(0, Math.round(chart.width - chart.chartArea.right));
            legendEl.style.paddingLeft = `${leftPad}px`;
            legendEl.style.paddingRight = `${rightPad}px`;
        }
    };

    _charts[canvasId] = new Chart(ctx, {
        type: 'line',
        data: { labels, datasets: styledDatasets },
        plugins: [splitTiePointsPlugin, axesHoverHighlightPlugin, syncLegendAlignmentPlugin],
        options: {
            responsive: true,
            maintainAspectRatio: false,
            layout: { padding: { top: 38, right: 12, bottom: 4, left: 6 } },
            interaction: { mode: 'index', intersect: true },
            plugins: {
                legend: {
                    display: false
                },
                tooltip: {
                    mode: 'index',
                    intersect: true,
                    position: 'nearest',
                    backgroundColor: '#ffffff',
                    titleColor: '#1a2340',
                    bodyColor: '#1f2937',
                    borderColor: '#cbd5e1',
                    borderWidth: 1,
                    padding: 10,
                    boxPadding: 6,
                    bodySpacing: 4,
                    usePointStyle: true,
                    filter: function (tooltipItem) {
                        return (tooltipItem.parsed.y ?? 0) > 0;
                    },
                    itemSort: function (a, b) {
                        const diff = (b.parsed.y ?? 0) - (a.parsed.y ?? 0);
                        if (diff !== 0) return diff;
                        return (a.dataset.label || '').localeCompare(b.dataset.label || '');
                    },
                    callbacks: {
                        title: function () {
                            return '';
                        }
                    }
                }
            },
            scales: {
                x: {
                    title: { display: false },
                    grid: { color: '#f0f0f0' },
                    ticks: {
                        autoSkip: false,
                        maxRotation: 0,
                        callback: function (value, index, ticks) {
                            const label = this.getLabelForValue(value);
                            const day = parseInt(label, 10);
                            const lastDay = ticks.length;
                            if (day === 1 || (day % 5 === 0 && index !== lastDay - 2) || index === lastDay - 1) {
                                const padDay = String(day).padStart(2, '0');
                                return padMonth ? `${padDay}/${padMonth}` : padDay;
                            }
                            return null;
                        }
                    }
                },
                y: {
                    title: { display: false },
                    beginAtZero: true,
                    max: escalaY.max,
                    ticks: { stepSize: escalaY.stepSize, precision: 0, autoSkip: false },
                    grid: { color: '#f0f0f0' }
                }
            }
        }
    });
};

window.toggleDashboardOperator = function (canvasId, label, visible) {
    const chart = _charts[canvasId];
    if (!chart) return;

    const idx = chart.data.datasets.findIndex((ds) => ds.label === label);
    if (idx === -1) return;

    chart.setDatasetVisibility(idx, visible);

    // Recalcula o topo do eixo Y considerando apenas as empresas visíveis (zoom automático)
    let maxVisible = 0;
    chart.data.datasets.forEach((ds, i) => {
        if (chart.isDatasetVisible(i) && Array.isArray(ds.data)) {
            const dsMax = Math.max(0, ...ds.data);
            if (dsMax > maxVisible) maxVisible = dsMax;
        }
    });

    const escalaY = calcularEscalaY(maxVisible);
    chart.options.scales.y.max = escalaY.max;
    chart.options.scales.y.ticks.stepSize = escalaY.stepSize;

    chart.update();
};

window.destroyDashboardChart = function (canvasId) {
    if (_charts[canvasId]) {
        if (_charts[canvasId].$hoverRafId) {
            cancelAnimationFrame(_charts[canvasId].$hoverRafId);
        }
        _charts[canvasId].destroy();
        delete _charts[canvasId];
    }
};

window.extendSession = async function () {
    try {
        const res = await fetch('/extend-session', { method: 'POST' });
        if (!res.ok) return '';
        const data = await res.json();
        return data ? JSON.stringify(data) : '';
    } catch {
        return '';
    }
};

window.spidDownloadFile = function (url) {
    const a = document.createElement('a');
    a.href = url;
    a.download = '';
    a.style.display = 'none';
    document.body.appendChild(a);
    a.click();
    setTimeout(() => a.remove(), 1000);
};
